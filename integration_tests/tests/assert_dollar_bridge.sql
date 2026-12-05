{{ config(enabled=po_core.pocore_client_config__module_enabled('movement')) }}
-- The dollar bridge on pocore__year (calendar years; as_of = 2026-09-30). Zero rows = pass.
--
-- 1. It balances every year:
--    revenue = last_year_revenue + upgrade - downgrade - lost + new + reactivated
--    and upgraded + same + downgraded donors = retained donors.
-- 2. Hand-calculated values (same donor-years as assert_donor_movement):
--   year  last  upgrade  lost  new  revenue  retained  dollar_retention
--   2021   -      0       0    30     30        0      -
--   2022   30     0      30     0      0        0      0/30  = 0
--   2023   0      0       0    75     75        0      -     (no giving last year)
--   2024   75    25      25   100    175       75      75/75 = 1.0   (D01 50 -> 75 up; D02 25 lost)
--   2025  175    50      75   290    440      150      150/175       (D03 100 -> 150 up; D01 75 lost;
--                                                                     new D04 40 + D06 0 + D10 250)
--   2026  440     0     440    60     60        0      0/440 = 0     (partial year)
-- The fixture has no downgrades or reactivations; the balance check covers those on real data.

with bridge as (
    select * from {{ ref('pocore__year') }}
),

unbalanced as (
    select fiscal_year, 'does not balance' as problem
    from bridge
    where abs(coalesce(last_year_revenue, 0) + revenue_upgrade - revenue_downgrade - revenue_lost
              + revenue_new + revenue_reactivated - revenue) > 0.005
       or upgraded_donors + same_donors + downgraded_donors
          != second_year_donors + continuing_donors + reactivated_second_year_donors
),

expected as (
    select 2021 as fiscal_year, cast(null as double) as last_year_revenue, 0.0 as revenue_upgrade, 0.0 as revenue_lost, 30.0 as revenue_new, 30.0 as revenue, 0.0 as revenue_retained, cast(null as double) as dollar_retention union all
    select 2022, 30.0,   0.0,  30.0,   0.0,   0.0,   0.0, 0.0 union all
    select 2023,  0.0,   0.0,   0.0,  75.0,  75.0,   0.0, null union all
    select 2024, 75.0,  25.0,  25.0, 100.0, 175.0,  75.0, 1.0 union all
    select 2025, 175.0, 50.0,  75.0, 290.0, 440.0, 150.0, 150.0 / 175.0 union all
    select 2026, 440.0,  0.0, 440.0,  60.0,  60.0,   0.0, 0.0
),

wrong as (
    select expected.fiscal_year, 'wrong values' as problem
    from expected
    left join bridge on bridge.fiscal_year = expected.fiscal_year
    where bridge.fiscal_year is null
       or (bridge.last_year_revenue is null) != (expected.last_year_revenue is null)
       or abs(coalesce(bridge.last_year_revenue, 0) - coalesce(expected.last_year_revenue, 0)) > 0.005
       or abs(bridge.revenue_upgrade - expected.revenue_upgrade) > 0.005
       or bridge.revenue_downgrade != 0
       or abs(bridge.revenue_lost - expected.revenue_lost) > 0.005
       or abs(bridge.revenue_new - expected.revenue_new) > 0.005
       or bridge.revenue_reactivated != 0
       or abs(bridge.revenue - expected.revenue) > 0.005
       or abs(bridge.revenue_retained - expected.revenue_retained) > 0.005
       or (bridge.dollar_retention is null) != (expected.dollar_retention is null)
       or abs(coalesce(bridge.dollar_retention, 0) - coalesce(expected.dollar_retention, 0)) > 0.0001
)

select * from unbalanced
union all
select * from wrong
