-- Long-run windows (v0.11.0): within 2 and 3 years. Zero rows = pass.
-- 1. They only grow: gave_365d <= gave_730d <= gave_1095d, and the same for actual giving
--    (gifts are only ever added; a refund is dated when it happens, so allow net revenue to fall).
-- 2. The next gift as survival data (0.24.0): next_gave_date within 1095 days; days_to_next_gift is its distance
--    and never more than days_observed; days_observed = days to as_of, at most 1095; gave_1095d = 1 exactly when
--    there is a next gift.
-- 3. Hand value: D01 (first gift 2023-01-15, $50; $75 on 2024-12-10). At the 2023-01-31 month-end:
--    365 days -> nothing (the $75 is on day 679); 730 and 1095 days -> gave, $75. Both windows complete
--    (2025-01-30 and 2026-01-30 are before as_of 2026-09-30). next_gave_date 2024-12-10, days_to_next_gift 679,
--    days_observed 1095 (1338 days to as_of, capped).

with

month_end as (select * from {{ ref('pocore__snapshot__person_month_end') }}),

not_growing as (
    select person_id as detail, 'gave_Nd shrinks as N grows' as problem
    from month_end
    where gave_365d > gave_730d or gave_730d > gave_1095d
),

next_gift_inconsistent as (
    select person_id as detail, 'next gift columns disagree' as problem
    from month_end
    where next_gave_date > cast({{ dbt.dateadd('day', 1095, 'month_end_date') }} as date)
       or days_to_next_gift != {{ dbt.datediff('month_end_date', 'next_gave_date', 'day') }}
       or days_to_next_gift > days_observed
       or days_observed > 1095 or days_observed < 0
       or (next_gave_date is not null) != (gave_1095d = 1)
),

wrong_d01 as (
    select 'D01' as detail, 'wrong hand values at 2023-01-31' as problem
    from month_end
    where person_id = 'D01' and month_end_date = cast('2023-01-31' as date)
      and not (gave_365d = 0 and gave_730d = 1 and gave_1095d = 1
               and abs(revenue_uncapped_730d - 75) < 0.01 and abs(revenue_uncapped_1095d - 75) < 0.01
               and is_complete_730d and is_complete_1095d
               and next_gave_date = cast('2024-12-10' as date) and days_to_next_gift = 679 and days_observed = 1095)
),

d01_missing as (
    select 'D01' as detail, 'no 2023-01-31 row for D01' as problem
    having (select count(*) from month_end where person_id = 'D01' and month_end_date = cast('2023-01-31' as date)) = 0
)

select * from not_growing
union all select * from next_gift_inconsistent
union all select * from wrong_d01
union all select * from d01_missing
