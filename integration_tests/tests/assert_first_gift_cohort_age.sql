{{ config(enabled=po_core.pocore_client_config__module_enabled('cohort')) }}

-- Hand-calculated first-gift cohorts (as_of = 2026-09-30; horizons 3, 6, 12, 24, 36). Zero rows = pass.
-- A window [first gift, first gift + N months) is observed when it ends on or before 2026-10-01.
--
--   donor  channel       first gift   eligible giving                       cost
--   D09    Direct Mail   2021-04-18   30                                    -   (2021: no spend)
--   D01    Web           2023-01-15   50; +75 on 2024-12-10 (month 23)      10
--   D02    Direct Mail   2023-03-02   25                                    80 (spend: DM 2023 $80 / 1)
--   D03    Event         2024-06-10   100; +150 on 2025-11-20 (month 17)    -
--   D04    Web           2025-09-01   40                                    150 (spend: Web 2025 $300 / 2)
--   D06    Web           2025-01-05   60, refunded 2025-01-20 -> 0          150
--   D10    Major Gifts   2025-06-01   250 (the 2026 $5,000 is ineligible)   -
--   D05    Face to Face  2026-07-01   20 recurring x 3 (Jul-Sep) -> 60      30 (own cost beats spend's 500)
--
-- Cap = nearest-rank 95th percentile of giving to date among observed donors above $0: with one or
-- two donors that's the largest, so on this fixture the cap never binds (capped = uncapped). The
-- cap's behaviour on real volumes is checked on BigQuery against PERCENTILE_CONT.
-- Second gift: D01 by month 24, D03 by month 24. D05's routine recurring payments don't count.
-- Return per $1 (v0.13.0, with seeds/raw_spend.csv): 2023 cost per new person (10 + 80) / 2 = 45; value
-- (50 + 25) / 2 = 37.5 -> 0.8333, then (125 + 25) / 2 = 75 -> 1.6667. 2025: cost 150; (40 + 0) / 2 = 20 -> 0.1333
-- (D10 has no cost). 2026 (D05: 60 / 30 = 2.0).
-- has_full_history: only 2026 (5 years after the first year of data, 2021).
-- Value index (channel rows, month 12 for 2025): Web (40 + 0) / 2 = 20 vs cohort 290 / 3 -> 0.2069;
-- Major Gifts 250 -> 2.5862. Month 24 for 2023: Web 125 vs 75 -> 1.6667; Direct Mail 25 -> 0.3333.

with expected as (
    select 2021 as cohort_year, 3 as age_months, 1 as started, 1 as observed, 30.0 as revenue_to_date, 30.0 as value_to_date, 30.0 as cap_amount, 30.0 as capped_revenue_to_date, 0 as gave_again, cast(null as double) as return_per_dollar union all
    select 2021,  6, 1, 1,  30.0,  30.0,  30.0,  30.0, 0, null union all
    select 2021, 12, 1, 1,  30.0,  30.0,  30.0,  30.0, 0, null union all
    select 2021, 24, 1, 1,  30.0,  30.0,  30.0,  30.0, 0, null union all
    select 2021, 36, 1, 1,  30.0,  30.0,  30.0,  30.0, 0, null union all
    select 2023,  3, 2, 2,  75.0,  37.5,  50.0,  75.0, 0, 0.8333333333 union all
    select 2023,  6, 2, 2,  75.0,  37.5,  50.0,  75.0, 0, 0.8333333333 union all
    select 2023, 12, 2, 2,  75.0,  37.5,  50.0,  75.0, 0, 0.8333333333 union all
    select 2023, 24, 2, 2, 150.0,  75.0, 125.0, 150.0, 1, 1.6666666667 union all
    select 2023, 36, 2, 2, 150.0,  75.0, 125.0, 150.0, 1, 1.6666666667 union all
    select 2024,  3, 1, 1, 100.0, 100.0, 100.0, 100.0, 0, null union all
    select 2024,  6, 1, 1, 100.0, 100.0, 100.0, 100.0, 0, null union all
    select 2024, 12, 1, 1, 100.0, 100.0, 100.0, 100.0, 0, null union all
    select 2024, 24, 1, 1, 250.0, 250.0, 250.0, 250.0, 1, null union all
    select 2024, 36, 1, 0,   0.0,  null,  null,   0.0, 0, null union all
    select 2025,  3, 3, 3, 290.0, 290.0 / 3, 250.0, 290.0, 0, 0.1333333333 union all
    select 2025,  6, 3, 3, 290.0, 290.0 / 3, 250.0, 290.0, 0, 0.1333333333 union all
    select 2025, 12, 3, 3, 290.0, 290.0 / 3, 250.0, 290.0, 0, 0.1333333333 union all
    select 2025, 24, 3, 0,   0.0,  null,  null,   0.0, 0, null union all
    select 2025, 36, 3, 0,   0.0,  null,  null,   0.0, 0, null union all
    select 2026,  3, 1, 1,  60.0,  60.0,  60.0,  60.0, 0,  2.0 union all
    select 2026,  6, 1, 0,   0.0,  null,  null,   0.0, 0, null union all
    select 2026, 12, 1, 0,   0.0,  null,  null,   0.0, 0, null union all
    select 2026, 24, 1, 0,   0.0,  null,  null,   0.0, 0, null union all
    select 2026, 36, 1, 0,   0.0,  null,  null,   0.0, 0, null
),

actual as (
    select * from {{ ref('pocore__cohort__age') }} where cohort_type = 'first_gift'
),

wrong_whole as (
    select cast(expected.cohort_year as {{ dbt.type_string() }}) || ' month ' || cast(expected.age_months as {{ dbt.type_string() }}) as detail,
           'wrong whole-cohort values' as problem
    from expected
    left join actual
        on actual.cohort_year = expected.cohort_year and actual.age_months = expected.age_months
    where actual.cohort_year is null
       or actual.people_started   != expected.started
       or actual.people_observed  != expected.observed
       or abs(actual.revenue_to_date - expected.revenue_to_date) > 0.001
       or (actual.value_to_date is null) != (expected.value_to_date is null)
       or abs(coalesce(actual.value_to_date, 0) - coalesce(expected.value_to_date, 0)) > 0.001
       or (actual.cap_amount is null) != (expected.cap_amount is null)
       or abs(coalesce(actual.cap_amount, 0) - coalesce(expected.cap_amount, 0)) > 0.001
       or abs(actual.capped_revenue_to_date - expected.capped_revenue_to_date) > 0.001
       or actual.people_gave_again != expected.gave_again
       or (actual.second_gift_rate is null) != (expected.observed = 0)
       or (actual.return_per_dollar is null) != (expected.return_per_dollar is null)
       or abs(coalesce(actual.return_per_dollar, 0) - coalesce(expected.return_per_dollar, 0)) > 0.001
       or actual.has_full_history != (expected.cohort_year = 2026)
       -- sustainer-only columns stay empty on first-gift rows
       or actual.people_giving is not null or actual.survival_rate is not null or actual.revenue is not null
),

row_count as (
    select cast(count(*) as {{ dbt.type_string() }}) as detail, 'expected 25 first_gift rows' as problem
    from actual
    having count(*) != 25
),

expected_index as (
    select 2025 as cohort_year, 12 as age_months, 'Web' as breakdown_value, 20.0 / (290.0 / 3) as value_index union all
    select 2025, 12, 'Major Gifts', 250.0 / (290.0 / 3) union all
    select 2023, 24, 'Web', 125.0 / 75.0 union all
    select 2023, 24, 'Direct Mail', 25.0 / 75.0
),

wrong_index as (
    select expected_index.breakdown_value as detail, 'wrong value_index' as problem
    from expected_index
    left join {{ ref('pocore__cohort__age__breakdown') }} as breakdown
        on  breakdown.cohort_type     = 'first_gift'
        and breakdown.breakdown_by    = 'acquisition_channel'
        and breakdown.cohort_year     = expected_index.cohort_year
        and breakdown.age_months      = expected_index.age_months
        and breakdown.breakdown_value = expected_index.breakdown_value
    where breakdown.cohort_year is null
       or abs(breakdown.value_index - expected_index.value_index) > 0.0001
)

select * from wrong_whole
union all select * from row_count
union all select * from wrong_index
