-- The lapsed segment at the latest month-end (2026-09-30), from the segment columns and stage tenure. Zero rows = pass.
--
-- std_lapsed_v1 at 2026-09-30 = {D01, D04, D06, D10} (see assert_segment_membership_2026_09_30).
--   08-31 lapsed: D01, D06, D10. D04 was still active (only gift 2025-09-01 -> 364 days).
--   09-30: D04 is at 394 days -> lapsed. So 1 person ENTERS lapsed (D04) and nobody leaves.

with standard_segments as (select * from {{ ref('standard_segments') }}),

month_ends as (select * from {{ ref('foundation__person__month_end') }}),

checks as (

    select 'people in std_lapsed_v1' as check_name,
           (select count(*) from standard_segments
             where is_std_lapsed_v1 and month_end_date = cast('2026-09-30' as date)) as actual,
           4 as expected
    union all
    select 'D01+D04+D06+D10 in std_lapsed_v1',
           (select count(*) from standard_segments
             where is_std_lapsed_v1 and month_end_date = cast('2026-09-30' as date)
               and person_id in ('D01', 'D04', 'D06', 'D10')),
           4
    union all
    select 'entered lapsed 2026-09',
           (select count(*) from month_ends
             where month_end_date = cast('2026-09-30' as date)
               and lifecycle_stage = 'lapsed' and months_since_stage_entered = 0),
           1
    union all
    select 'left lapsed 2026-09',
           (select count(*) from month_ends
             where month_end_date = cast('2026-09-30' as date)
               and previous_lifecycle_stage = 'lapsed' and lifecycle_stage <> 'lapsed'),
           0

)

select * from checks
where actual is null or actual != expected
