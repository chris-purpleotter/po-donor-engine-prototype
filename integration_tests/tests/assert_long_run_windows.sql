-- Long-run windows (v0.11.0): within 2 and 3 years. Zero rows = pass.
-- 1. They only grow: gave_365d <= gave_730d <= gave_1095d, and the same for actual giving
--    (gifts are only ever added; a refund is dated when it happens, so allow net revenue to fall).
-- 2. next_gave_date still looks only 365 days ahead (the report's "when they gave" adds up to gave_365d).
-- 3. Hand value: D01 (first gift 2023-01-15, $50; $75 on 2024-12-10). At the 2023-01-31 month-end:
--    365 days -> nothing (the $75 is on day 679); 730 and 1095 days -> gave, $75. Both windows complete
--    (2025-01-30 and 2026-01-30 are before as_of 2026-09-30).

with

month_end as (select * from {{ ref('pocore_foundation__person__month_end') }}),

not_growing as (
    select person_id as detail, 'gave_Nd shrinks as N grows' as problem
    from month_end
    where gave_365d > gave_730d or gave_730d > gave_1095d
),

leaky_next_gift as (
    select person_id as detail, 'next_gave_date beyond 365 days' as problem
    from month_end
    where next_gave_date > cast({{ dbt.dateadd('day', 365, 'month_end_date') }} as date)
),

wrong_d01 as (
    select 'D01' as detail, 'wrong hand values at 2023-01-31' as problem
    from month_end
    where person_id = 'D01' and month_end_date = cast('2023-01-31' as date)
      and not (gave_365d = 0 and gave_730d = 1 and gave_1095d = 1
               and abs(revenue_uncapped_730d - 75) < 0.01 and abs(revenue_uncapped_1095d - 75) < 0.01
               and is_complete_730d and is_complete_1095d)
),

d01_missing as (
    select 'D01' as detail, 'no 2023-01-31 row for D01' as problem
    having (select count(*) from month_end where person_id = 'D01' and month_end_date = cast('2023-01-31' as date)) = 0
)

select * from not_growing
union all select * from leaky_next_gift
union all select * from wrong_d01
union all select * from d01_missing
