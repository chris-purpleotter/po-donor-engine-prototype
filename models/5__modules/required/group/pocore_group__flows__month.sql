{#
  pocore_group__flows__month — movement into and out of each group, month by month.
  ONE ROW = one group x one snapshot date (month-end), for every month-end the group has
  at least one member.

    donors_entering  in the group at this month-end, but not at the previous one
                     (newly acquired, newly lapsed, newly reactivated, newly created, ...)
    donors_leaving   in the group at the previous month-end, but not at this one
                     (counted at THIS month-end, the first one they're missing from)

  The first snapshot in the data has no previous month-end to compare against, so its
  flows are null (otherwise everyone would look like they "entered").

  Read by pocore__group__month (as people_entering / people_leaving).
#}

with

pocore_foundation__person__group__month_end as (select * from {{ ref('pocore_foundation__person__group__month_end') }}),

membership as (

    select group_id, person_id, month_end_date as snapshot_date
    from pocore_foundation__person__group__month_end

),

-- Each snapshot date with the month-end before it
-- (the day before the first of the snapshot's month).
snapshot_pairs as (

    select distinct
        snapshot_date,
        cast({{ dbt.dateadd('day', -1, dbt.date_trunc('month', 'snapshot_date')) }} as date) as previous_snapshot_date
    from membership

),

first_snapshot as (
    select min(snapshot_date) as snapshot_date from membership
),

-- In the group now, but not at the previous month-end: anti-join this month to last month.
entering as (

    select this_month.group_id, this_month.snapshot_date, count(*) as donors_entering
    from membership as this_month
    inner join snapshot_pairs
        on snapshot_pairs.snapshot_date = this_month.snapshot_date
    left join membership as last_month
        on  last_month.group_id      = this_month.group_id
        and last_month.person_id     = this_month.person_id
        and last_month.snapshot_date = snapshot_pairs.previous_snapshot_date
    where last_month.person_id is null
    group by this_month.group_id, this_month.snapshot_date

),

-- In the group at the previous month-end, but not now: anti-join last month to this month.
-- Counted against the CURRENT month's snapshot_date.
leaving as (

    select last_month.group_id, snapshot_pairs.snapshot_date, count(*) as donors_leaving
    from membership as last_month
    inner join snapshot_pairs
        on snapshot_pairs.previous_snapshot_date = last_month.snapshot_date
    left join membership as this_month
        on  this_month.group_id      = last_month.group_id
        and this_month.person_id     = last_month.person_id
        and this_month.snapshot_date = snapshot_pairs.snapshot_date
    where this_month.person_id is null
    group by last_month.group_id, snapshot_pairs.snapshot_date

),

-- The output grain: every group x month-end where the group has members.
group_months as (

    select distinct group_id, snapshot_date from membership

)

select
    group_months.group_id,
    group_months.snapshot_date,
    case when group_months.snapshot_date = first_snapshot.snapshot_date then null
         else coalesce(entering.donors_entering, 0) end           as donors_entering,
    case when group_months.snapshot_date = first_snapshot.snapshot_date then null
         else coalesce(leaving.donors_leaving, 0) end             as donors_leaving
from group_months
cross join first_snapshot
left join entering
    on  entering.group_id      = group_months.group_id
    and entering.snapshot_date = group_months.snapshot_date
left join leaving
    on  leaving.group_id      = group_months.group_id
    and leaving.snapshot_date = group_months.snapshot_date
