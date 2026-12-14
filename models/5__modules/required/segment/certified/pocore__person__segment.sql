{#
  pocore__person__segment — ONE ROW PER PERSON x SEGMENT, as of the latest month-end.
  The roster: "who is in this segment right now?", the list someone acts on (mailing, calls,
  CRM tag). Counting rows for one segment = counting its people. A person can be in several
  segments (custom segments may overlap), so filter to one segment before counting.

  Certified (a convenience table): who the person is (pocore__person) and their state
  at that month-end (pocore__person__month_end) are repeated for display and filtering.
  The client's own person columns aren't copied: join their people model on person_id.
  Built from pocore__person__segment__month_end, keeping only the latest month-end.
#}

with

pocore__person__segment__month_end as (select * from {{ ref('pocore__person__segment__month_end') }}),

pocore__person as (select * from {{ ref('pocore__person') }}),

pocore__person__month_end as (select * from {{ ref('pocore__person__month_end') }}),

-- The latest month-end any segment has members at (the as_of month-end in practice).
latest as (

    select max(month_end_date) as month_end_date
    from pocore__person__segment__month_end

)

select
    membership.person_id,
    membership.segment_id,
    membership.segment_label,
    membership.segment_source,
    membership.month_end_date,
    month_end.lifecycle_stage,
    person.acquisition_channel,
    person.region,
    month_end.first_gift_date,
    month_end.first_gift_band,
    month_end.last_gift_date,
    month_end.days_since_last_gift,
    month_end.gift_count_lifetime,
    month_end.net_giving_lifetime,
    month_end.lifetime_giving_band,
    month_end.net_giving_12m,
    month_end.is_recurring_active,
    month_end.is_reactivated
from pocore__person__segment__month_end as membership
inner join latest
    on membership.month_end_date = latest.month_end_date
inner join pocore__person as person
    on person.person_id = membership.person_id
inner join pocore__person__month_end as month_end
    on  month_end.person_id      = membership.person_id
    and month_end.month_end_date = membership.month_end_date
