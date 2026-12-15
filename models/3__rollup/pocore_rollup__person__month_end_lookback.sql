{#
  pocore_rollup__person__month_end_lookback — ONE ROW PER PERSON x MONTH-END (month_end_date), from
  the first month-end on or after the person's created_at. Every value is computed AS OF that
  date, from KPI-eligible gifts dated on or before it only (SPEC §5, D6): no peeking ahead.
  This column list is the menu for segment rules (published as pocore_columns__person_month_end).

  Design (simple on purpose):
    1. month_ends   : the last snapshot_lookback_months month-ends up to as_of (dbt.date_spine, portable)
    2. person_month_ends : every person x every month-end on or after their created_at
    3. snapshot_gifts / per_snapshot : join each row to the person's gifts dated on/before the snapshot, mark each
                          gift's windows once, then aggregate
    4. with_last_gift   : add the last gift's amount and the days_since_* values
    5. flagged          : D6 flags (sustainer, new, reactivated)
    6. final select     : bands and lifecycle stage (who the person is lives on pocore__person)

  D6 refund rule, used throughout: counts and recency ignore refunds (a refund isn't a gift);
  amounts (net_giving_*) are net of them (refunds are negative).

  Trade-off: each person's gifts are scanned once per snapshot (fine at nonprofit
  scale). An incremental/windowed version is a later optimization (SPEC §5).

  Gifts come ONLY from pocore_event__gift (the gift's columns + the engine's definitions),
  never from pocore_input__gifts.

  A new as-of-month-end column for every client (say, emergency gifts in the last 12 months) is written here,
  in per_snapshot like the others, and added to pocore_columns__person_month_end.

  Vars: snapshot_lookback_months, recurring_active_days (as_of: yesterday, or var as_of in the tests).
#}
{%- set lookback_months = var("snapshot_lookback_months") | int -%}
{%- set recurring_active_days = var("recurring_active_days") | int -%}
{%- set bands = pocore_engine_config__bands() -%}
{#- The month spine runs from the first month in the lookback up to (not including) the month after as_of. -#}
{%- set first_month_sql = dbt.dateadd(
    "month",
    -(lookback_months - 1),
    dbt.date_trunc("month", pocore_client_config__as_of_date()),
) -%}
{%- set after_last_month_sql = dbt.dateadd(
    "month", 1, dbt.date_trunc("month", pocore_client_config__as_of_date())
) -%}

with
    -- Inputs: people from the entity layer, gifts from the event layer (never input)
    pocore_entity__person as (select * from {{ ref("pocore_entity__person") }}),

    pocore_event__gift as (select * from {{ ref("pocore_event__gift") }}),

    month_starts as (

        {{ dbt.date_spine("month", first_month_sql, after_last_month_sql) }}

    ),

    -- Step 1: snapshot dates = month-ends on or before as_of (never a future date). If as_of is
    -- mid-month, its own month has no month-end yet and is dropped, leaving one fewer snapshot.
    month_ends as (

        select
            cast(
                {{ dbt.last_day("cast(date_month as date)", "month") }} as date
            ) as month_end_date
        from month_starts
        where
            cast({{ dbt.last_day("cast(date_month as date)", "month") }} as date)
            <= {{ pocore_client_config__as_of_date() }}

    ),

    -- Step 2: every person at every month-end on or after the day their record was created.
    person_month_ends as (

        select
            pocore_entity__person.person_id,
            month_ends.month_end_date,
            -- file age: days since the person's record was created (people.created_at), as of the month-end
            {{ dbt.datediff('pocore_entity__person.created_at', 'month_ends.month_end_date', 'day') }} as days_since_created
        from pocore_entity__person
        cross join month_ends
        where pocore_entity__person.created_at <= month_ends.month_end_date

    ),

    -- KPI-eligible gifts (refunds included: amounts are net of them), with the engine's definitions.
    gifts as (

        select *
        from pocore_event__gift
        where is_kpi_eligible

    ),

    -- Step 3a: each person x snapshot date with their gifts dated on or before it (people with no gifts yet keep one
    -- row with nulls: left join), and which window each gift falls in. Windows, all ending at the month_end_date:
    --   in_12m          gift_date after the same day 12 months earlier
    --   in_ytd          same calendar year as the snapshot (not fiscal year)
    --   in_prior_year   the calendar year before the snapshot's
    -- is_real: not a refund (D6: counts, recency and largest gift use real gifts; amounts are net of refunds).
    snapshot_gifts as (

        select
            person_month_ends.person_id,
            person_month_ends.month_end_date,
            person_month_ends.days_since_created,
            gifts.gift_date,
            gifts.amount,
            gifts.gift_number,
            gifts.is_first_gift,
            gifts.is_recurring_payment,
            gifts.is_reactivation_gift,
            not gifts.is_refund                                                                     as is_real,
            gifts.gift_date > {{ dbt.dateadd("month", -12, "person_month_ends.month_end_date") }}          as in_12m,
            extract(year from gifts.gift_date) = extract(year from person_month_ends.month_end_date)       as in_ytd,
            extract(year from gifts.gift_date) = extract(year from person_month_ends.month_end_date) - 1   as in_prior_year
        from person_month_ends
        left join
            gifts
            on gifts.person_id = person_month_ends.person_id
            and gifts.gift_date <= person_month_ends.month_end_date

    ),

    -- Step 3b: everything about each person's giving up to each snapshot date. No gifts yet: counts 0, sums 0,
    -- dates null.
    per_snapshot as (

        select
            person_id,
            month_end_date,
            days_since_created,

            -- the first real gift (is_first_gift: eligible, not a refund; one per person), once it has happened
            max(case when is_first_gift then gift_date end)                     as first_gift_date,
            max(case when is_first_gift then amount end)                        as first_gift_amount,
            max(case when is_real then gift_date end)                           as last_gift_date,
            max(case when is_recurring_payment then gift_date end)              as last_recurring_date,
            max(case when is_reactivation_gift then gift_date end)              as last_reactivation_date,
            count(case when is_reactivation_gift then 1 end)                    as reactivations_lifetime,

            -- largest gift, and the number of the latest one (looked up in step 4)
            max(case when is_real then amount end)                              as largest_gift_lifetime,
            max(case when is_real and in_12m then amount end)                   as largest_gift_12m,
            max(case when is_real then gift_number end)                         as last_gift_number,

            count(case when is_real then 1 end)                                 as gift_count_lifetime,
            coalesce(sum(amount), 0)                                            as net_giving_lifetime,
            count(case when is_real and in_12m then 1 end)                      as gift_count_12m,
            coalesce(sum(case when in_12m then amount end), 0)                  as net_giving_12m,
            count(case when is_real and in_ytd then 1 end)                      as gift_count_ytd,
            coalesce(sum(case when in_ytd then amount end), 0)                  as net_giving_ytd,
            count(case when is_real and in_prior_year then 1 end)               as gift_count_prior_year,
            coalesce(sum(case when in_prior_year then amount end), 0)           as net_giving_prior_year

        from snapshot_gifts
        group by person_id, month_end_date, days_since_created

    ),

    -- Step 4: the latest gift's amount, and days since each key date (null when that date is null).
    with_last_gift as (

        select
            per_snapshot.*,
            last_gift.amount as last_gift_amount,
            {{ dbt.datediff("per_snapshot.last_gift_date", "per_snapshot.month_end_date", "day") }}
            as days_since_last_gift,
            {{ dbt.datediff("per_snapshot.first_gift_date", "per_snapshot.month_end_date", "day") }}
            as days_since_first_gift,
            {{ dbt.datediff("per_snapshot.last_recurring_date", "per_snapshot.month_end_date", "day") }}
            as days_since_last_recurring,
            {{ dbt.datediff("per_snapshot.last_reactivation_date", "per_snapshot.month_end_date", "day") }}
            as days_since_reactivation
        from per_snapshot
        -- the latest real gift: gift_number is unique per person among real gifts
        left join
            gifts as last_gift
            on last_gift.person_id = per_snapshot.person_id
            and last_gift.gift_number = per_snapshot.last_gift_number

    ),

    -- Step 5: flags (D6). Each is false (not null) when its date is missing.
    --   is_recurring_active  a recurring payment in the last recurring_active_days (the sustainer rule)
    --   is_new_donor         first gift in the last 90 days (matches the 'new' stage label)
    --   is_reactivated       a win-back gift in the last active_days (365)
    flagged as (

        select
            with_last_gift.*,
            (
                with_last_gift.days_since_last_recurring is not null
                and with_last_gift.days_since_last_recurring <= {{ recurring_active_days }}
            ) as is_recurring_active,
            (
                with_last_gift.first_gift_date is not null
                and with_last_gift.days_since_first_gift <= 90
            ) as is_new_donor,
            (
                with_last_gift.days_since_reactivation is not null
                and with_last_gift.days_since_reactivation <= {{ pocore_engine_config__active_days() }}
            ) as is_reactivated
        from with_last_gift

    )

select
    flagged.person_id,
    flagged.month_end_date,

    -- file age (prospects: how long they have been in the file without giving)
    flagged.days_since_created,

    -- first gift
    flagged.first_gift_date,
    flagged.days_since_first_gift,  -- building block: custom "new" rules
    flagged.first_gift_amount,
    {{ pocore_helpers__band_case('flagged.first_gift_amount', bands.first_gift_band.bands, bands.first_gift_band.missing) }} as first_gift_band,
    extract(year from flagged.first_gift_date) as first_gift_year,

    -- recency
    flagged.last_gift_date,
    extract(year from flagged.last_gift_date) as last_gift_year,
    flagged.days_since_last_gift,

    -- giving totals
    flagged.gift_count_12m,
    flagged.net_giving_12m,
    flagged.gift_count_lifetime,
    flagged.net_giving_lifetime,
    {{ pocore_helpers__band_case('flagged.net_giving_lifetime', bands.lifetime_giving_band.bands, bands.lifetime_giving_band.missing) }} as lifetime_giving_band,
    flagged.net_giving_ytd,
    flagged.net_giving_prior_year,

    -- largest and latest gift (refunds ignored)
    flagged.largest_gift_lifetime,
    flagged.largest_gift_12m,
    flagged.last_gift_amount,
    -- calendar-year LYBUNT: gave last year, nothing yet this year
    (
        flagged.gift_count_prior_year > 0 and flagged.gift_count_ytd = 0
    ) as gave_prior_year_not_ytd,

    -- flags (and the building block behind the sustainer heuristic)
    flagged.is_new_donor,
    flagged.is_reactivated,
    flagged.is_recurring_active,
    flagged.days_since_last_recurring,  -- building block: custom sustainer windows
    flagged.days_since_reactivation,  -- days since the latest comeback (null: never)
    flagged.reactivations_lifetime,  -- comebacks after a 12+ month gap, to date

    -- lifecycle stage (D6: first match wins). Labels: pocore_engine_config__lifecycle_stages().
    -- active_days (365): active = last real gift within 12 months, lapsed = the 12 months after
    -- that, deep_lapsed = longer ago, prospect = no real gift yet.
    case
        when flagged.is_recurring_active
        then 'sustainer'
        when flagged.is_new_donor
        then 'new'
        when flagged.days_since_last_gift <= {{ pocore_engine_config__active_days() }}
        then 'active'
        when flagged.days_since_last_gift <= {{ 2 * pocore_engine_config__active_days() }}
        then 'lapsed'
        when flagged.last_gift_date is not null
        then 'deep_lapsed'
        else 'prospect'
    end as lifecycle_stage

from flagged
