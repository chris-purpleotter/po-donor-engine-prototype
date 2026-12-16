{#
  pocore__activity — ONE ROW PER EVENT, every type: the event spine (pocore_event__activity), finished.
  Shared columns and sequence labels only; each type's detail is in its own table, joined on source_id
  (gifts: pocore__gift.gift_id). Person attributes are NOT copied: join pocore__person on person_id.
  next_gift_date / days_to_next_gift / days_observed look ahead of the event: outcomes, never features.
#}

with

pocore_event__activity as (select * from {{ ref('pocore_event__activity') }})

select
    activity_id,
    person_id,
    activity_date,
    activity_type,
    source_id,
    amount,
    is_counted,
    previous_month_end_date,
    activity_number,
    previous_same_type_date,
    days_since_previous_same_type,
    last_gift_date,
    days_since_last_gift,
    next_gift_date,
    days_to_next_gift,
    days_observed
from pocore_event__activity
