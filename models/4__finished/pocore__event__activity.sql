{#
  One row per event of any type; each type's detail is in its own table, joined on source_id.
  Snapshot columns joined via previous_month_end_date are null for 'not_yet_on_file' / 'before_history':
  filter them with = true, not = false, or those rows drop out.
#}

with

pocore_base__activity as (select * from {{ ref('pocore_base__activity') }}),

pocore_rollup__person__month_end_lookback as (select * from {{ ref('pocore_rollup__person__month_end_lookback') }}),

history_start as (
    select min(month_end_date) as first_month_end_date from pocore_rollup__person__month_end_lookback
)

select
    pocore_base__activity.activity_id,
    pocore_base__activity.person_id,
    pocore_base__activity.activity_date,
    pocore_base__activity.activity_type,
    pocore_base__activity.source_id,
    pocore_base__activity.amount,
    pocore_base__activity.is_counted,
    pocore_base__activity.previous_month_end_date,
    {{ pocore_sql__stage_before(
        'pocore_rollup__person__month_end_lookback.lifecycle_stage',
        'pocore_base__activity.previous_month_end_date',
        'history_start.first_month_end_date'
    ) }} as stage_before,
    pocore_base__activity.activity_number,
    pocore_base__activity.previous_same_type_date,
    pocore_base__activity.days_since_previous_same_type,
    pocore_base__activity.last_gift_date,
    pocore_base__activity.days_since_last_gift,
    pocore_base__activity.next_gift_date,
    pocore_base__activity.days_to_next_gift,
    pocore_base__activity.days_observed
from pocore_base__activity
left join pocore_rollup__person__month_end_lookback
    on  pocore_rollup__person__month_end_lookback.person_id      = pocore_base__activity.person_id
    and pocore_rollup__person__month_end_lookback.month_end_date = pocore_base__activity.previous_month_end_date
cross join history_start
