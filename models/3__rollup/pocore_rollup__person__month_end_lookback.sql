{#
  pocore_rollup__person__month_end_lookback — ONE ROW PER PERSON x MONTH-END (snapshot_date), from
  the first month-end on or after the person's created_at. Every value is computed AS OF that
  date, from KPI-eligible gifts dated on or before it only (SPEC §5, D6): no peeking ahead.
  This column list is the menu for segment rules (published as pocore_columns__person_month_end).

  Design (simple on purpose):
    1. snapshot_dates   : the last snapshot_lookback_months month-ends up to as_of (dbt.date_spine, portable)
    2. donor_dates      : every person x every snapshot date on or after their created_at
    3. per_snapshot     : join each row to the person's gifts dated on/before the snapshot; aggregate
    4. with_first_and_last_gift : add first gift, last gift amount and the days_since_* values
    5. flagged          : D6 flags (sustainer, new, reactivated)
    6. final select     : person attributes, bands, lifecycle stage and rollup_* columns

  D6 refund rule, used throughout: counts and recency ignore refunds (a refund isn't a gift);
  amounts (net_giving_*) are net of them (refunds are negative).

  Trade-off: each person's gifts are scanned once per snapshot (fine at nonprofit
  scale). An incremental/windowed version is a later optimization (SPEC §5).

  Gifts come ONLY from pocore_event__gift (the gift's columns + the engine's definitions),
  never from pocore_input__gifts. Custom rollups (var `rollups`, macro pocore_client_config__rollups) are
  generated into the same pass over gifts as rollup_* columns.
  The CTE names `donor_dates` and `gifts` are load-bearing: the SQL from macro pocore_sql__rollup
  refers to them (donor_dates.snapshot_date, gifts.<column>), and a rollup's `where` is written
  over the columns of `gifts`. Don't rename them without changing that macro.

  Vars: as_of (required), snapshot_lookback_months, recurring_active_days, rollups.
#}
{%- set lookback_months = var("snapshot_lookback_months") | int -%}
{%- set recurring_active_days = var("recurring_active_days") | int -%}
{%- set rollups = pocore_client_config__rollups() -%}
{#- the client's gifts model, referenced outside any condition so dbt always records the dependency -#}
{%- set client_gifts_model = pocore_client_config__input_model('gifts') -%}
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
    snapshot_dates as (

        select
            cast(
                {{ dbt.last_day("cast(date_month as date)", "month") }} as date
            ) as snapshot_date
        from month_starts
        where
            cast({{ dbt.last_day("cast(date_month as date)", "month") }} as date)
            <= {{ pocore_client_config__as_of_date() }}

    ),

    -- Step 2: every person at every snapshot date on or after the day their record was created.
    -- (Named donor_dates for pocore_sql__rollup; it includes prospects.)
    donor_dates as (

        select pocore_entity__person.person_id, snapshot_dates.snapshot_date
        from pocore_entity__person
        cross join snapshot_dates
        where pocore_entity__person.created_at <= snapshot_dates.snapshot_date

    ),

    -- KPI-eligible gifts (refunds included: amounts are net of them), with the engine's
    -- definitions, plus one true/false column per custom rollup's `where` (rollup_match_<n>,
    -- numbered by the rollup's position in the list, so pocore_sql__rollup can find it).
    {#- a rollup's `where` can name the client's own gift columns: joined from their gifts model, only when
        some rollup has a `where` (pocore_client_config__client_columns) -#}
    {%- set rollup_wheres = rollups | selectattr('where') | list %}
    {%- set client_gift_columns = pocore_client_config__client_columns('gifts', adapter.get_columns_in_relation(ref('pocore_event__gift')) | map(attribute='name') | list if execute else []) if rollup_wheres else [] %}
    {%- if client_gift_columns %}
    client_gifts as (
        select
            cast(gift_id as {{ dbt.type_string() }}) as gift_id
            {%- for c in client_gift_columns %},
            {{ c }}
            {%- endfor %}
        from {{ client_gifts_model }}
    ),
    {%- endif %}

    gifts as (

        select
            pocore_event__gift.*
            {%- for c in client_gift_columns %},
            client_gifts.{{ c }}
            {%- endfor %}
            {%- for r in rollups %}{% if r.where %},
            ({{ r.where }}) as rollup_match_{{ loop.index }}
            {%- endif %}{% endfor %}
        from pocore_event__gift
        {%- if client_gift_columns %}
        left join client_gifts on client_gifts.gift_id = pocore_event__gift.gift_id
        {%- endif %}
        where pocore_event__gift.is_kpi_eligible

    ),

    -- Each person's first real gift (is_first_gift: eligible, not a refund). Joined without a date
    -- condition, so with_first_and_last_gift hides it at snapshots before it happened.
    first_gift as (

        select person_id, gift_date as first_gift_date, amount as first_gift_amount
        from gifts
        where is_first_gift

    ),

    -- Step 3: everything about each person's giving up to each snapshot date (D6 refund rule
    -- above). People with no gifts yet keep their row (left join): counts 0, sums 0, dates null.
    -- Windows, all ending at the snapshot_date:
    --   12m          gift_date after the same day 12 months earlier
    --   ytd          same calendar year as the snapshot (not fiscal year)
    --   prior_year   the calendar year before the snapshot's
    per_snapshot as (

        select
            donor_dates.person_id,
            donor_dates.snapshot_date,

            max(
                case when not gifts.is_refund then gifts.gift_date end
            ) as last_gift_date,
            max(
                case
                    when gifts.is_recurring_payment
                    then gifts.gift_date
                end
            ) as last_recurring_date,
            max(
                case when gifts.is_reactivation_gift then gifts.gift_date end
            ) as last_reactivation_date,
            count(
                case when gifts.is_reactivation_gift then 1 end
            ) as reactivations_lifetime,

            -- largest gift, and the number of the latest one (looked up in step 4; refunds ignored)
            max(case when not gifts.is_refund then gifts.amount end) as largest_gift_lifetime,
            max(
                case
                    when
                        not gifts.is_refund
                        and gifts.gift_date
                        > {{ dbt.dateadd("month", -12, "donor_dates.snapshot_date") }}
                    then gifts.amount
                end
            ) as largest_gift_12m,
            max(
                case when not gifts.is_refund then gifts.gift_number end
            ) as last_gift_number,

            count(case when not gifts.is_refund then 1 end) as gift_count_lifetime,
            coalesce(sum(gifts.amount), 0) as net_giving_lifetime,

            count(
                case
                    when
                        not gifts.is_refund
                        and gifts.gift_date
                        > {{ dbt.dateadd("month", -12, "donor_dates.snapshot_date") }}
                    then 1
                end
            ) as gift_count_12m,
            coalesce(
                sum(
                    case
                        when
                            gifts.gift_date
                            > {{ dbt.dateadd("month", -12, "donor_dates.snapshot_date") }}
                        then gifts.amount
                    end
                ),
                0
            ) as net_giving_12m,

            coalesce(
                sum(
                    case
                        when
                            extract(year from gifts.gift_date)
                            = extract(year from donor_dates.snapshot_date)
                        then gifts.amount
                    end
                ),
                0
            ) as net_giving_ytd,
            count(
                case
                    when
                        not gifts.is_refund
                        and extract(year from gifts.gift_date)
                        = extract(year from donor_dates.snapshot_date)
                    then 1
                end
            ) as gift_count_ytd,

            coalesce(
                sum(
                    case
                        when
                            extract(year from gifts.gift_date)
                            = extract(year from donor_dates.snapshot_date) - 1
                        then gifts.amount
                    end
                ),
                0
            ) as net_giving_prior_year,
            count(
                case
                    when
                        not gifts.is_refund
                        and extract(year from gifts.gift_date)
                        = extract(year from donor_dates.snapshot_date) - 1
                    then 1
                end
            ) as gift_count_prior_year

            {#- Custom rollups (var `rollups`): one column each, SQL from macro pocore_sql__rollup.
                (A Jinja comment, not SQL `--`: the comma below would otherwise land inside it.) #}
            {%- for r in rollups %},
            {{ pocore_sql__rollup(r, "gifts.rollup_match_" ~ loop.index) }} as {{ r.name }}
            {%- endfor %}

        from donor_dates
        left join
            gifts
            on gifts.person_id = donor_dates.person_id
            and gifts.gift_date <= donor_dates.snapshot_date
        group by donor_dates.person_id, donor_dates.snapshot_date

    ),

    -- Step 4: first gift (only once it has happened), the latest gift's amount, and days since
    -- each key date (null when that date is null).
    with_first_and_last_gift as (

        select
            per_snapshot.*,
            case
                when first_gift.first_gift_date <= per_snapshot.snapshot_date
                then first_gift.first_gift_date
            end as first_gift_date,
            case
                when first_gift.first_gift_date <= per_snapshot.snapshot_date
                then first_gift.first_gift_amount
            end as first_gift_amount,
            last_gift.amount as last_gift_amount,
            {{ dbt.datediff("per_snapshot.last_gift_date", "per_snapshot.snapshot_date", "day") }}
            as days_since_last_gift,
            case
                when first_gift.first_gift_date <= per_snapshot.snapshot_date  -- null until the first gift happens
                then {{ dbt.datediff("first_gift.first_gift_date", "per_snapshot.snapshot_date", "day") }}
            end as days_since_first_gift,
            {{ dbt.datediff("per_snapshot.last_recurring_date", "per_snapshot.snapshot_date", "day") }}
            as days_since_last_recurring,
            {{ dbt.datediff("per_snapshot.last_reactivation_date", "per_snapshot.snapshot_date", "day") }}
            as days_since_reactivation
        from per_snapshot
        left join first_gift on first_gift.person_id = per_snapshot.person_id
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
            with_first_and_last_gift.*,
            (
                with_first_and_last_gift.days_since_last_recurring is not null
                and with_first_and_last_gift.days_since_last_recurring <= {{ recurring_active_days }}
            ) as is_recurring_active,
            (
                with_first_and_last_gift.first_gift_date is not null
                and with_first_and_last_gift.days_since_first_gift <= 90
            ) as is_new_donor,
            (
                with_first_and_last_gift.days_since_reactivation is not null
                and with_first_and_last_gift.days_since_reactivation <= {{ pocore_engine_config__active_days() }}
            ) as is_reactivated
        from with_first_and_last_gift

    )

select
    flagged.person_id,
    flagged.snapshot_date,

    -- donor attributes (current values, allowed under D7)
    pocore_entity__person.created_at,
    pocore_entity__person.person_type,
    pocore_entity__person.is_deceased,
    pocore_entity__person.region,
    pocore_entity__person.acquisition_channel,
    pocore_entity__person.acquisition_theme,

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
    {#- Custom rollups (var `rollups`, macro pocore_client_config__rollups). #}
    {%- for r in rollups %}, flagged.{{ r.name }} {%- endfor %}

from flagged
inner join pocore_entity__person on pocore_entity__person.person_id = flagged.person_id
