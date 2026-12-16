-- Hand-calculated baselines at month-end 2025-09-30 (as_of = 2026-09-30), from the segment columns and the
-- month-end outcomes: what pocore-insights pools into each segment's usual rate. Zero rows = pass.
--
-- Stages at 2025-09-30: D01 active (294d), D03 lapsed (477d), D06 active (268d),
-- D10 active (121d; capital gift later is excluded), D04 new, D05 prospect;
-- D02 deep_lapsed; D08 org and D09 deceased excluded; D07 not yet created.
--
-- std_lapsed_v1, gave, 180d, all: {D03}; D03 gives 2025-11-20 (51d) -> n=1, rate 1.0
-- std_active_v1, gave, 365d, all: {D01, D06, D10}; no eligible gift by 2026-09-30
--                                 -> n=3, rate 0.0; window ends 2026-09-30 = as_of -> complete
-- cust_givers_web_v1 (has given, recruited on the web): givers at 2025-09-30 on the web = D01, D04,
--   D06 (n=3). None gives an eligible gift in the next 365 days -> rate 0.0.

with expected as (
    select 'std_lapsed_v1' as segment_id, 180 as outcome_window_days, 1 as n, 1.0 as value, 1 as is_window_complete union all
    select 'std_active_v1',               365, 3, 0.0, 1 union all
    select 'cust_givers_web_v1',          365, 3, 0.0, 1
),

month_ends as (select * from {{ ref('foundation__snapshot__person_month_end') }}),

members as (
    select 'std_lapsed_v1' as segment_id, person_id, month_end_date from {{ ref('foundation__snapshot__person_month_end') }} where is_std_lapsed_v1
    union all
    select 'std_active_v1', person_id, month_end_date from {{ ref('foundation__snapshot__person_month_end') }} where is_std_active_v1
    union all
    select 'cust_givers_web_v1', person_id, month_end_date from {{ ref('client_segments') }} where is_cust_givers_web_v1
),

actual as (
    select
        members.segment_id,
        count(*)                                                                                  as n,
        avg(case when members.segment_id = 'std_lapsed_v1' then month_ends.gave_180d else month_ends.gave_365d end) as value,
        min(case when (case when members.segment_id = 'std_lapsed_v1' then month_ends.is_complete_180d
                            else month_ends.is_complete_365d end) then 1 else 0 end)             as is_window_complete
    from members
    inner join month_ends
        on  month_ends.person_id      = members.person_id
        and month_ends.month_end_date = members.month_end_date
    where members.month_end_date = cast('2025-09-30' as date)
    group by members.segment_id
)

select expected.*, actual.n as actual_n, actual.value as actual_value, actual.is_window_complete as actual_complete
from expected
left join actual on actual.segment_id = expected.segment_id
where actual.segment_id is null
   or actual.n != expected.n
   or abs(actual.value - expected.value) > 0.0001
   or actual.is_window_complete != expected.is_window_complete
