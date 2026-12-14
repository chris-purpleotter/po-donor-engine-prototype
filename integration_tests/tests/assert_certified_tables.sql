-- Serving tables agree with the hand-calculated fixtures at the latest snapshot (2026-09-30).
-- Zero rows = pass.
--
-- std_lapsed_v1 at 2026-09-30 = {D01, D04, D06, D10} (see assert_group_membership).
--   summary: people_in_segment = 4, primary window 180
--   roster:  exactly those 4 donors
--   members: 4 rows in the membership table at 2026-09-30; D04 joined that month-end, nobody left

with checks as (

    select 'summary people_in_segment' as check_name,
           (select people_in_segment from {{ ref('pocore__segment') }} where segment_id = 'std_lapsed_v1') as actual,
           4 as expected
    union all
    select 'summary outcome_window_days',
           (select outcome_window_days from {{ ref('pocore__segment') }} where segment_id = 'std_lapsed_v1'),
           180
    union all
    select 'roster count',
           (select count(*) from {{ ref('pocore__person__segment') }} where segment_id = 'std_lapsed_v1'),
           4
    union all
    select 'roster D01+D04+D06+D10',
           (select count(*) from {{ ref('pocore__person__segment') }}
             where segment_id = 'std_lapsed_v1' and person_id in ('D01', 'D04', 'D06', 'D10')),
           4
    union all
    -- Flows into std_lapsed_v1 at 2026-09-30 vs 2026-08-31:
    --   08-31 lapsed: D01, D06, D10. D04 was still active (only gift 2025-09-01 -> 364 days).
    --   09-30: D04 is at 394 days -> lapsed. So 1 donor ENTERS (D04) and nobody leaves.
    select 'terms joining lapsed 2026-09',
           (select count(*) from {{ ref('pocore__person__segment__term') }}
             where segment_id = 'std_lapsed_v1' and joined_month_end = cast('2026-09-30' as date)),
           1
    union all
    select 'terms leaving lapsed 2026-09',
           (select count(*) from {{ ref('pocore__person__segment__term') }}
             where segment_id = 'std_lapsed_v1' and left_month_end = cast('2026-09-30' as date)),
           0
    union all
    select 'members at 2026-09-30',
           (select count(*) from {{ ref('pocore__person__segment__month_end') }}
             where segment_id = 'std_lapsed_v1' and month_end_date = cast('2026-09-30' as date)),
           4

)

select * from checks
where actual is null or actual != expected
