{{ config(enabled=po_core.pocore_client_config__module_enabled('movement')) }}

-- v0.12.0 same-period columns on pocore__year. Zero rows = pass. as_of = 2026-09-30 (calendar years),
-- so every year is cut at Sep 30. Hand values from seeds/raw_gifts.csv (individuals, eligible gifts):
--   2023: D01 Jan $50, D02 Mar $25                          -> $75, 2 donors (= whole year)
--   2024: D03 Jun $100 (D01's Dec $75 is after Sep 30)      -> $100, 1 donor (whole year $175)
--   2025: D10 Jun $250, D04 Sep $40, D06 Jan $60 refunded   -> $290, 3 donors (D03's Nov $150 is out)
--   2026: in progress, so same period = the whole year to date; last_year_same_* = 2025's.

with expected as (
    select 2023 as fiscal_year, cast('2023-09-30' as date) as end_date, 75.0 as revenue, 2 as donors union all
    select 2024, cast('2024-09-30' as date), 100.0, 1 union all
    select 2025, cast('2025-09-30' as date), 290.0, 3
),

year_rows as (select * from {{ ref('pocore__year') }}),

hand as (
    select expected.fiscal_year, 'same period hand value' as problem
    from expected
    left join year_rows on year_rows.fiscal_year = expected.fiscal_year
    where year_rows.fiscal_year is null
       or year_rows.same_period_end_date is distinct from expected.end_date
       or abs(year_rows.same_period_revenue - expected.revenue) > 0.001
       or year_rows.same_period_donors is distinct from expected.donors
),

current_year as (
    select fiscal_year, 'current year: same period must equal the year so far' as problem
    from year_rows
    where is_partial_year
      and (abs(same_period_revenue - revenue) > 0.001
           or same_period_donors is distinct from total_donors
           or same_period_end_date is distinct from cast('2026-09-30' as date)
           or abs(last_year_same_period_revenue - 290) > 0.001
           or last_year_same_period_donors is distinct from 3)
),

never_more as (
    select fiscal_year, 'same period exceeds the whole year' as problem
    from year_rows
    where same_period_donors > total_donors
)

select * from hand
union all select * from current_year
union all select * from never_more
