-- Test planning on the fixture's 14 segments at 2026-09-30. Hand-worked inputs: assert_segment_membership_2026_09_30
-- and assert_segment_baselines. Recent / typical / same season are the same month-ends for every segment with the
-- same window (180 days: typical = Apr 2025 - Mar 2026, std_lapsed 5 gave of 12 person-months). cust_could_go_monthly:
-- recent Apr-Jun 2026, 3 of 26 started monthly, $40 more each ($3.20 = 8 people x 0.01 x $40). Zero rows = pass.

with expected as (
    select 'cust_big_gift' as segment_id, 2 as people_in_segment, 'gave' as primary_kpi, 180 as outcome_window_days, 0.0 as rate_recent, 0.272727273 as rate_typical, 0.5 as rate_same_season, 'same_season' as planning_basis, null as detectable_lift, false as is_testable, true as is_unstable, null as revenue_per_extra_donor
    union all select 'cust_board', 1, 'gave', 180, 0.0, 0.166666667, 0.0, 'same_season', null, false, true, null
    union all select 'cust_could_go_monthly', 8, 'started_monthly', 90, 0.115384615, 0.03125, 0.0, 'same_season', 0.0, false, true, 40.0
    union all select 'cust_givers', 7, 'gave', 180, 0.0, 0.092307692, 0.176470588, 'same_season', 1.13051262, false, true, null
    union all select 'cust_givers_web', 3, 'gave', 180, 0.0, 0.0, 0.0, 'same_season', null, false, false, null
    -- 90-day window: recent Apr-Jun 2026, same season Aug-Oct 2025, typical Jul 2025-Jun 2026. cust_individuals: 3 of 23,
    -- 3 of 20, 6 of 84; worth $120 / 3 - $0 / 20 = $40; lift 2.801585 * sqrt(0.15 * 0.85 * (1/6.8 + 1/1.2)) = 0.9905
    union all select 'cust_individuals', 8, 'gave', 90, 0.130434783, 0.071428571, 0.15, 'same_season', 0.990509876, false, true, 40.0
    union all select 'cust_lapsed_individuals', 4, 'gave', 90, 0.0, 0.166666667, 1.0, 'same_season', null, false, true, null
    union all select 'cust_lapsed_100', 2, 'gave', 180, 0.0, 0.555555556, 1.0, 'same_season', null, false, true, null
    union all select 'std_active', 1, 'gave', 365, 0.0, 0.269230769, 0.0, 'same_season', null, false, true, null
    union all select 'std_deep_lapsed', 1, 'gave', 365, 0.0, 0.0, 0.0, 'same_season', null, false, false, null
    union all select 'std_lapsed', 4, 'gave', 180, 0.0, 0.416666667, 1.0, 'same_season', null, false, true, null
    union all select 'std_new', 0, 'gave', 90, null, 0.0, 0.0, 'same_season', null, false, false, null
    union all select 'std_prospect', 1, 'gave', 365, 1.0, 0.55, 1.0, 'same_season', null, false, true, null
    union all select 'std_sustainer', 1, 'retained', 365, null, null, null, null, null, false, false, null
),

actual as (select * from {{ ref('foundation__entity__segment') }})

select expected.segment_id, actual.segment_id as actual_segment_id
from expected
full outer join actual
    on actual.segment_id = expected.segment_id
where actual.segment_id is null
   or expected.segment_id is null
   or actual.people_in_segment <> expected.people_in_segment
   or actual.primary_kpi <> expected.primary_kpi
   or actual.outcome_window_days <> expected.outcome_window_days
   or coalesce(actual.planning_basis, '-') <> coalesce(expected.planning_basis, '-')
   or actual.is_testable <> expected.is_testable
   or actual.is_unstable <> expected.is_unstable
   or (actual.rate_recent is null) <> (expected.rate_recent is null) or abs(actual.rate_recent - expected.rate_recent) > 0.000001
   or (actual.rate_typical is null) <> (expected.rate_typical is null) or abs(actual.rate_typical - expected.rate_typical) > 0.000001
   or (actual.rate_same_season is null) <> (expected.rate_same_season is null) or abs(actual.rate_same_season - expected.rate_same_season) > 0.000001
   or (actual.detectable_lift is null) <> (expected.detectable_lift is null) or abs(actual.detectable_lift - expected.detectable_lift) > 0.000001
   or (actual.revenue_per_extra_donor is null) <> (expected.revenue_per_extra_donor is null) or abs(actual.revenue_per_extra_donor - expected.revenue_per_extra_donor) > 0.000001
