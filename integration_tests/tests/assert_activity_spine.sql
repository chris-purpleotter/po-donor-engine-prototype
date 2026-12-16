-- The event spine (pocore__event__activity) against the gift table and by hand. Returns failing rows.
-- 1. Every gift is on the spine once, and nothing else is typed 'gift'.
-- 2. For gifts, the spine's labels equal the gift table's (pocore_base__gift reads them from the spine since
--    2026-12-16; this still catches a broken join): activity_number = gift_number,
--    previous_same_type_date = previous_gift_date, days_since_previous_same_type = days_since_previous_gift.
-- 3. Every assignment row is on the spine (the fixture's assignees are all in people).
-- 4. Hand values, D01's ye_2024 assignment on 2024-11-01 (as_of 2026-09-30): see the checks below.

with

pocore__event__activity as (select * from {{ ref('pocore__event__activity') }}),

pocore__event__gift as (select * from {{ ref('pocore__event__gift') }}),

gift_rows as (
    select * from pocore__event__activity where activity_type = 'gift'
),

gift_mismatches as (
    select
        coalesce(pocore__event__gift.gift_id, gift_rows.source_id) as id,
        'gift label or row mismatch' as problem
    from gift_rows
    full outer join pocore__event__gift on pocore__event__gift.gift_id = gift_rows.source_id
    where pocore__event__gift.gift_id is null
       or gift_rows.source_id is null
       or gift_rows.amount <> pocore__event__gift.amount
       or gift_rows.activity_date <> pocore__event__gift.gift_date
       or gift_rows.is_counted <> (pocore__event__gift.is_kpi_eligible and not pocore__event__gift.is_refund)
       or coalesce(gift_rows.activity_number, -1) <> coalesce(pocore__event__gift.gift_number, -1)
       or coalesce(gift_rows.previous_same_type_date, cast('1900-01-01' as date))
          <> coalesce(pocore__event__gift.previous_gift_date, cast('1900-01-01' as date))
       or coalesce(gift_rows.days_since_previous_same_type, -1) <> coalesce(pocore__event__gift.days_since_previous_gift, -1)
),

assignment_count as (
    select 'assignment rows' as id, 'expected 9 assignment rows' as problem
    from pocore__event__activity
    where activity_type = 'experiment_assignment'
    having count(*) <> 9
),

d01_assignment as (
    select * from pocore__event__activity where activity_id = 'experiment_assignment:ye_2024|D01'
),

d01_gifts as (
    select
        max(case when gift_date < cast('2024-11-01' as date) then gift_date end) as expected_last,
        min(case when gift_date > cast('2024-11-01' as date) then gift_date end) as expected_next
    from pocore__event__gift
    where person_id = 'D01' and is_kpi_eligible and not is_refund
),

d01_mismatch as (
    select 'D01 ye_2024' as id, 'hand values' as problem
    from d01_assignment
    cross join d01_gifts
    where d01_assignment.activity_number <> 1
       or d01_assignment.amount is not null
       or coalesce(d01_assignment.last_gift_date, cast('1900-01-01' as date)) <> coalesce(d01_gifts.expected_last, cast('1900-01-01' as date))
       or coalesce(d01_assignment.next_gift_date, cast('1900-01-01' as date)) <> coalesce(d01_gifts.expected_next, cast('1900-01-01' as date))
       or d01_assignment.days_observed <> 698
    union all
    select 'D01 ye_2024', 'missing' from (select 1 as one) as one_row
    where not exists (select 1 from d01_assignment)
)

select * from gift_mismatches
union all select * from assignment_count
union all select * from d01_mismatch
