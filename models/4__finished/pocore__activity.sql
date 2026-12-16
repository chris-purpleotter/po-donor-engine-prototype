{#
  pocore__activity — ONE ROW PER EVENT, every type: the event spine (pocore_event__activity), finished.
  Shared columns and sequence labels only; each type's detail is in its own table, joined on source_id
  (gifts: pocore__gift.gift_id). Person attributes are NOT copied: join pocore__person on person_id.
  next_gift_date / days_to_next_gift / days_observed look ahead of the event: outcomes, never features.

  stage_before: the person's lifecycle stage at previous_month_end_date, never null ('not_yet_on_file' when they
  joined the file after it, 'before_history' when it is before the snapshot history; pocore_sql__stage_before).
  Use it for "who was this contact sent to". Other month-end columns reached through the month-end link are null
  for those two groups: filter them with = true, never = false (that drops the groups silently).
#}

with

pocore_event__activity as (select * from {{ ref('pocore_event__activity') }}),

pocore_rollup__person__month_end_lookback as (select * from {{ ref('pocore_rollup__person__month_end_lookback') }}),

history_start as (
    select min(month_end_date) as first_month_end_date from pocore_rollup__person__month_end_lookback
)

select
    pocore_event__activity.activity_id,
    pocore_event__activity.person_id,
    pocore_event__activity.activity_date,
    pocore_event__activity.activity_type,
    pocore_event__activity.source_id,
    pocore_event__activity.amount,
    pocore_event__activity.is_counted,
    pocore_event__activity.previous_month_end_date,
    {{ pocore_sql__stage_before(
        'pocore_rollup__person__month_end_lookback.lifecycle_stage',
        'pocore_event__activity.previous_month_end_date',
        'history_start.first_month_end_date'
    ) }} as stage_before,
    pocore_event__activity.activity_number,
    pocore_event__activity.previous_same_type_date,
    pocore_event__activity.days_since_previous_same_type,
    pocore_event__activity.last_gift_date,
    pocore_event__activity.days_since_last_gift,
    pocore_event__activity.next_gift_date,
    pocore_event__activity.days_to_next_gift,
    pocore_event__activity.days_observed
from pocore_event__activity
left join pocore_rollup__person__month_end_lookback
    on  pocore_rollup__person__month_end_lookback.person_id      = pocore_event__activity.person_id
    and pocore_rollup__person__month_end_lookback.month_end_date = pocore_event__activity.previous_month_end_date
cross join history_start
