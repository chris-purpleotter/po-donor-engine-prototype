{# As-of giving facts per person x month-end, from KPI-eligible gifts dated on or before the month-end. #}
{%- set lookback_months = var("snapshot_lookback_months") | int -%}
{%- set recurring_active_days = var("recurring_active_days") | int -%}
{%- set bands = pocore_engine_config__bands() -%}
{%- set first_month_sql = dbt.dateadd(
    "month",
    -(lookback_months - 1),
    dbt.date_trunc("month", pocore_client_config__as_of_date()),
) -%}
{%- set after_last_month_sql = dbt.dateadd(
    "month", 1, dbt.date_trunc("month", pocore_client_config__as_of_date())
) -%}

with
    pocore_base__person as (select * from {{ ref("pocore_base__person") }}),

    pocore_base__gift as (select * from {{ ref("pocore_base__gift") }}),

    month_starts as (

        {{ dbt.date_spine("month", first_month_sql, after_last_month_sql) }}

    ),

    -- Month-ends on or before as_of: a mid-month as_of drops its own month.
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

    person_month_ends as (

        select
            pocore_base__person.person_id,
            month_ends.month_end_date,
            {{ dbt.datediff('pocore_base__person.created_at', 'month_ends.month_end_date', 'day') }} as days_since_created
        from pocore_base__person
        cross join month_ends
        where pocore_base__person.created_at <= month_ends.month_end_date

    ),

    -- Refunds stay in: net_giving_* sums are net of them.
    gifts as (

        select *
        from pocore_base__gift
        where is_kpi_eligible

    ),

    -- Counts, recency and largest gift use is_real (not a refund); sums use every row.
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

    per_snapshot as (

        select
            person_id,
            month_end_date,
            days_since_created,

            max(case when is_first_gift then gift_date end)                     as first_gift_date,
            max(case when is_first_gift then amount end)                        as first_gift_amount,
            max(case when is_real then gift_date end)                           as last_gift_date,
            max(case when is_recurring_payment then gift_date end)              as last_recurring_date,
            max(case when is_reactivation_gift then gift_date end)              as last_reactivation_date,
            count(case when is_reactivation_gift then 1 end)                    as reactivations_lifetime,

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
        -- gift_number is unique per person among real gifts
        left join
            gifts as last_gift
            on last_gift.person_id = per_snapshot.person_id
            and last_gift.gift_number = per_snapshot.last_gift_number

    ),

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

    flagged.days_since_created,

    flagged.first_gift_date,
    flagged.days_since_first_gift,
    flagged.first_gift_amount,
    {{ pocore_helpers__band_case('flagged.first_gift_amount', bands.first_gift_band.bands, bands.first_gift_band.missing) }} as first_gift_band,

    flagged.last_gift_date,
    flagged.days_since_last_gift,

    flagged.gift_count_12m,
    flagged.net_giving_12m,
    flagged.gift_count_lifetime,
    flagged.net_giving_lifetime,
    {{ pocore_helpers__band_case('flagged.net_giving_lifetime', bands.lifetime_giving_band.bands, bands.lifetime_giving_band.missing) }} as lifetime_giving_band,
    flagged.net_giving_ytd,
    flagged.net_giving_prior_year,

    flagged.largest_gift_lifetime,
    flagged.largest_gift_12m,
    flagged.last_gift_amount,
    -- calendar-year LYBUNT
    (
        flagged.gift_count_prior_year > 0 and flagged.gift_count_ytd = 0
    ) as gave_prior_year_not_ytd,

    flagged.is_new_donor,
    flagged.is_reactivated,
    flagged.is_recurring_active,
    flagged.days_since_last_recurring,
    flagged.days_since_reactivation,
    flagged.reactivations_lifetime,

    -- first match wins, so the order is the rule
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
