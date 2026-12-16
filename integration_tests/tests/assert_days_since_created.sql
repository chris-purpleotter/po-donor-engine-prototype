-- File age (0.24.0): days_since_created on pocore__snapshot__person_month_end. Zero rows = pass.
-- 1. Every row: days from people.created_at to the month-end, never negative (rows start at the first month-end
--    on or after created_at).
-- 2. Hand value: D07 (a prospect, created 2026-05-12) at the 2026-09-30 month-end: 19 + 30 + 31 + 31 + 30 = 141 days.

with

month_end as (select * from {{ ref('pocore__snapshot__person_month_end') }}),

people as (select * from {{ ref('pocore__entity__person') }}),

wrong as (
    select month_end.person_id as detail, 'days_since_created disagrees with created_at' as problem
    from month_end
    inner join people on people.person_id = month_end.person_id
    where month_end.days_since_created != {{ dbt.datediff('people.created_at', 'month_end.month_end_date', 'day') }}
       or month_end.days_since_created < 0
),

wrong_d07 as (
    select 'D07' as detail, 'expected 141 days at 2026-09-30' as problem
    from month_end
    where person_id = 'D07' and month_end_date = cast('2026-09-30' as date)
      and not (days_since_created = 141 and lifecycle_stage = 'prospect')
),

d07_missing as (
    select 'D07' as detail, 'no 2026-09-30 row for D07' as problem
    having (select count(*) from month_end where person_id = 'D07' and month_end_date = cast('2026-09-30' as date)) = 0
)

select * from wrong
union all select * from wrong_d07
union all select * from d07_missing
