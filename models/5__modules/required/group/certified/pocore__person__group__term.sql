{#
  pocore__person__group__term — ONE ROW PER PERSON x GROUP x TERM: each unbroken stretch of
  month-ends a person spent in a group, from the month they joined to the month they left.
  Someone who leaves and comes back has a second term (term_number 2).

  Built from pocore_foundation__person__group__month_end: a term is a run of CONSECUTIVE month-ends in it.
  Membership is checked at month-ends, so dates are month-ends, not days: a prospect who gave
  on Aug 12 "left" at Aug 31.

    joined_month_end    the first month-end of the term
    left_month_end      the first month-end they were NOT in the group after it (null: still in)
    months_in_group     month-ends in the term
    is_joined_before_data   in the group at the first month-end the engine looks at, so the real
                            start is earlier and unknown (snapshot_lookback_months). Leave these
                            out of "people who joined in month X" counts.

  Agrees with pocore__group__month: terms joining at a month-end = people_entering, terms
  leaving at it = people_leaving (tested).
#}

with

pocore_foundation__person__group__month_end as (select * from {{ ref('pocore_foundation__person__group__month_end') }}),

pocore_foundation__person__month_end as (select * from {{ ref('pocore_foundation__person__month_end') }}),

-- The first month-end the engine looks at (snapshot_lookback_months before as_of). A term
-- starting here may really have started earlier.
first_snapshot as (

    select min(month_end_date) as first_month_end_date
    from pocore_foundation__person__month_end

),

-- Find runs of consecutive month-ends ("gaps and islands"). Turn each month-end into a
-- running month number (year * 12 + month) and subtract the person's row number in the group.
-- Inside an unbroken run both go up by 1 each month, so the difference stays the same; a gap
-- (months out of the group) makes it jump. Same term_key = same term. E.g.
--   Jan (month 1, row 1) -> 0, Feb (2, 2) -> 0, May (5, 3) -> 2, Jun (6, 4) -> 2: two terms.
numbered as (

    select
        group_id,
        person_id,
        month_end_date,
        extract(year from month_end_date) * 12 + extract(month from month_end_date)
          - row_number() over (partition by group_id, person_id order by month_end_date)  as term_key
    from pocore_foundation__person__group__month_end

),

-- One row per term: when it started, its last month-end in the group, and its length.
terms as (

    select
        group_id,
        person_id,
        min(month_end_date)     as joined_month_end,
        max(month_end_date)     as last_month_end_in,
        count(*)                as months_in_group
    from numbered
    group by group_id, person_id, term_key

),

-- The latest month-end any group has members at. A term whose last month-end in the group
-- is this one is still running (left_month_end null).
latest as (

    select max(month_end_date) as latest_month_end_date
    from pocore_foundation__person__group__month_end

)

select
    terms.person_id,
    terms.group_id,
    row_number() over (partition by terms.group_id, terms.person_id order by terms.joined_month_end)  as term_number,
    terms.joined_month_end,
    -- the month-end after the term's last one = the first month-end they were missing from
    case when terms.last_month_end_in < latest.latest_month_end_date
         then cast({{ dbt.last_day(dbt.dateadd('month', 1, dbt.date_trunc('month', 'terms.last_month_end_in')), 'month') }} as date)
    end                                                                          as left_month_end,
    terms.months_in_group,
    (terms.joined_month_end = first_snapshot.first_month_end_date)               as is_joined_before_data
from terms
cross join latest
cross join first_snapshot
