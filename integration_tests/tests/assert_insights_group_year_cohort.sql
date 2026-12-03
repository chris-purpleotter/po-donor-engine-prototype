{{ config(enabled=po_core.pocore_client_config__module_enabled('insights')
                  and po_core.pocore_client_config__module_enabled('movement')
                  and po_core.pocore_client_config__module_enabled('cohort')) }}

-- Year by year for a group as of a month-end (v0.10.0). Zero rows = pass.
--
-- 1. Every group-year row balances like pocore__year:
--    revenue = last_year_revenue + upgrade - downgrade - lost + new + reactivated,
--    and upgraded + same + downgraded + new + reactivated = total donors.
-- 2. Hand values for cust_lapsed_100_v1 at 2026-09-30 (members D01 and D10; calendar years):
--      D01  2023 $50 (new), 2024 $75 (up $25), stopped in 2025
--      D10  2025 $250 (new; the 2026 $5,000 is ineligible), stopped in 2026
--    year  total new lost  last  upgrade  lost$  new$  revenue  retained$
--    2023    1    1   0      0      0       0     50     50       0
--    2024    1    0   0     50     25       0      0     75      75
--    2025    1    1   1     75      0      75    250    250       0
--    2026    0    0   1    250      0     250      0      0       0
--    First-gift value (whole-cohort caps never bind on the fixture, see assert_first_gift_cohort_age):
--      2023 cohort (D01): $50 at 3/6/12 months, $125 at 24/36 (second gift by 24)
--      2025 cohort (D10): $250 at 3/6/12; 24/36 not reached yet

with

group_year as (select * from {{ ref('pocore_export__insights_group_year') }}),

group_cohort as (select * from {{ ref('pocore_export__insights_group_cohort') }}),

unbalanced as (
    select group_id || ' ' || cast(fiscal_year as {{ dbt.type_string() }}) as detail, 'group year does not balance' as problem
    from group_year
    where abs(last_year_revenue + revenue_upgrade - revenue_downgrade - revenue_lost
              + revenue_new + revenue_reactivated - revenue) > 0.005
       or upgraded_donors + same_donors + downgraded_donors + new_donors + reactivated_donors != total_donors
),

expected_year as (
    select 2023 as fiscal_year, 1 as total_donors, 1 as new_donors, 0 as lost_donors, 0.0 as last_year_revenue, 0.0 as revenue_upgrade, 0.0 as revenue_lost, 50.0 as revenue_new, 50.0 as revenue, 0.0 as revenue_retained union all
    select 2024, 1, 0, 0,  50.0, 25.0,   0.0,   0.0,  75.0, 75.0 union all
    select 2025, 1, 1, 1,  75.0,  0.0,  75.0, 250.0, 250.0,  0.0 union all
    select 2026, 0, 0, 1, 250.0,  0.0, 250.0,   0.0,   0.0,  0.0
),

actual_year as (
    select * from group_year
    where group_id = 'cust_lapsed_100_v1' and month_end_date = cast('2026-09-30' as date)
),

wrong_year as (
    select cast(coalesce(expected_year.fiscal_year, actual_year.fiscal_year) as {{ dbt.type_string() }}) as detail,
           'wrong group year values' as problem
    from expected_year
    full outer join actual_year on actual_year.fiscal_year = expected_year.fiscal_year
    where expected_year.fiscal_year is null or actual_year.fiscal_year is null
       or actual_year.total_donors != expected_year.total_donors
       or actual_year.new_donors   != expected_year.new_donors
       or actual_year.lost_donors  != expected_year.lost_donors
       or abs(actual_year.last_year_revenue - expected_year.last_year_revenue) > 0.005
       or abs(actual_year.revenue_upgrade   - expected_year.revenue_upgrade) > 0.005
       or abs(actual_year.revenue_lost      - expected_year.revenue_lost) > 0.005
       or abs(actual_year.revenue_new       - expected_year.revenue_new) > 0.005
       or abs(actual_year.revenue           - expected_year.revenue) > 0.005
       or abs(actual_year.revenue_retained  - expected_year.revenue_retained) > 0.005
),

expected_cohort as (
    select 2023 as cohort_year, 3 as age_months, 1 as observed, 50.0 as revenue_to_date, 0 as gave_again union all
    select 2023,  6, 1,  50.0, 0 union all
    select 2023, 12, 1,  50.0, 0 union all
    select 2023, 24, 1, 125.0, 1 union all
    select 2023, 36, 1, 125.0, 1 union all
    select 2025,  3, 1, 250.0, 0 union all
    select 2025,  6, 1, 250.0, 0 union all
    select 2025, 12, 1, 250.0, 0 union all
    select 2025, 24, 0,   0.0, 0 union all
    select 2025, 36, 0,   0.0, 0
),

actual_cohort as (
    select * from group_cohort
    where group_id = 'cust_lapsed_100_v1' and month_end_date = cast('2026-09-30' as date)
),

wrong_cohort as (
    select cast(coalesce(expected_cohort.cohort_year, actual_cohort.cohort_year) as {{ dbt.type_string() }}) as detail,
           'wrong group cohort values' as problem
    from expected_cohort
    full outer join actual_cohort
        on  actual_cohort.cohort_year = expected_cohort.cohort_year
        and actual_cohort.age_months  = expected_cohort.age_months
    where expected_cohort.cohort_year is null or actual_cohort.cohort_year is null
       or actual_cohort.people_started  != 1
       or actual_cohort.people_observed != expected_cohort.observed
       or abs(actual_cohort.revenue_to_date        - expected_cohort.revenue_to_date) > 0.005
       or abs(actual_cohort.capped_revenue_to_date - expected_cohort.revenue_to_date) > 0.005
       or actual_cohort.people_gave_again != expected_cohort.gave_again
),

-- capping never raises a donor's value
capped_above as (
    select group_id as detail, 'capped revenue above actual' as problem
    from group_cohort
    where capped_revenue_to_date > revenue_to_date + 0.005
)

select * from unbalanced
union all select * from wrong_year
union all select * from wrong_cohort
union all select * from capped_above
