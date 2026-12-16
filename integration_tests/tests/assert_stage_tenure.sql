-- How long in the current lifecycle stage, hand-worked from the seeds (as_of 2026-09-30). Zero rows = pass.
--   D10: prospect from 2023-08-31, new 2025-06-30, active 2025-08-31, lapsed 2026-06-30 (still lapsed at as_of)
--   D01: active again 2024-12-31, lapsed 2025-12-31
--   D09: first month-end 2021-04-30 is the first the engine looks at, but D09 was created that month (2021-04-18),
--        so the start is known: not before data
with expected as (

    select 'D10' as person_id, cast('2023-08-31' as date) as month_end_date,
           cast(null as varchar) as previous_lifecycle_stage, 'prospect' as lifecycle_stage,
           cast('2023-08-31' as date) as stage_entered_month_end, 0 as months_since_stage_entered,
           'Entered this month' as stage_tenure_band, false as is_stage_entered_before_data
    union all select 'D10', cast('2025-06-30' as date), 'prospect', 'new',    cast('2025-06-30' as date), 0, 'Entered this month', false
    union all select 'D10', cast('2025-07-31' as date), 'new',      'new',    cast('2025-06-30' as date), 1, '1 - 2 months',      false
    union all select 'D10', cast('2026-06-30' as date), 'active',   'lapsed', cast('2026-06-30' as date), 0, 'Entered this month', false
    union all select 'D10', cast('2026-09-30' as date), 'lapsed',   'lapsed', cast('2026-06-30' as date), 3, '3 - 5 months',      false
    union all select 'D01', cast('2025-08-31' as date), 'active',   'active', cast('2024-12-31' as date), 8, '6 - 11 months',     false
    union all select 'D01', cast('2025-12-31' as date), 'active',   'lapsed', cast('2025-12-31' as date), 0, 'Entered this month', false
    union all select 'D09', cast('2021-04-30' as date), null,       'new',      cast('2021-04-30' as date), 0, 'Entered this month', false

)

select expected.person_id, expected.month_end_date
from expected
left join {{ ref('pocore__snapshot__person_month_end') }} as month_end
    on  month_end.person_id      = expected.person_id
    and month_end.month_end_date = expected.month_end_date
where month_end.person_id is null
   or month_end.previous_lifecycle_stage     is distinct from expected.previous_lifecycle_stage
   or month_end.lifecycle_stage              is distinct from expected.lifecycle_stage
   or month_end.stage_entered_month_end      is distinct from expected.stage_entered_month_end
   or month_end.months_since_stage_entered   is distinct from expected.months_since_stage_entered
   or month_end.stage_tenure_band            is distinct from expected.stage_tenure_band
   or month_end.is_stage_entered_before_data is distinct from expected.is_stage_entered_before_data
