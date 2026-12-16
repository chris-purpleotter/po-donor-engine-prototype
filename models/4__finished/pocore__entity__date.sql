{#
  One row per day, from the earliest event (gift, touch, test assignment), spend month, snapshot month or person
  created date to as_of.
  MetricFlow's time spine: every date a semantic model uses must fall in this range.
#}

with

pocore_base__gift as (select * from {{ ref('pocore_base__gift') }}),

pocore_rollup__person__month_end_lookback as (select * from {{ ref('pocore_rollup__person__month_end_lookback') }}),

pocore_base__person as (select * from {{ ref('pocore_base__person') }}),

pocore_base__activity as (select * from {{ ref('pocore_base__activity') }}),

pocore__event__spend as (select * from {{ ref('pocore__event__spend') }}),

bounds as (

    select cast(min(first_day) as date) as first_day
    from (
        select min(gift_date) as first_day from pocore_base__gift
        union all
        select cast({{ dbt.date_trunc('month', 'min(month_end_date)') }} as date) from pocore_rollup__person__month_end_lookback
        union all
        select cast(min(created_at) as date) from pocore_base__person
        union all
        select cast(min(activity_date) as date) from pocore_base__activity
        union all
        select cast(min(month) as date) from pocore__event__spend
    ) as candidate_starts

),

-- 40,000 days (~109 years) from first_day; calendar cuts them at as_of.
days as (

    select
        {# BigQuery: generated_number is FLOAT64 and INTERVAL needs an integer #}
        cast({{ dbt.dateadd('day', 'cast(series.generated_number as ' ~ dbt.type_int() ~ ') - 1', 'bounds.first_day') }} as date) as date_day
    from bounds
    cross join ({{ dbt.generate_series(40000) }}) as series

),

calendar as (

    select
        date_day,
        cast({{ dbt.date_trunc('month', 'date_day') }} as date)                        as month_start_date,
        cast({{ dbt.last_day('date_day', 'month') }} as date)                          as month_end_date,
        extract(year from date_day)                                                    as calendar_year,
        extract(quarter from date_day)                                                 as calendar_quarter,
        extract(month from date_day)                                                   as month_number,
        {{ pocore_helpers__fiscal_year('date_day') }}                                  as fiscal_year
    from days
    where date_day <= {{ pocore_client_config__as_of_date() }}

)

select
    calendar.*,
    (calendar.date_day = calendar.month_end_date)                                      as is_month_end,
    (calendar.month_end_date <= {{ pocore_client_config__as_of_date() }})                       as is_complete_month,
    (calendar.date_day = max(case when calendar.date_day = calendar.month_end_date
                                  then calendar.date_day end) over ())                 as is_latest_month_end
from calendar
