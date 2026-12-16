-- Days from created date to first gift, hand-worked from the seeds (as_of 2026-09-30). Zero rows = pass.
--   D05 created 2024-02-20, first gift 2026-07-01 (monthly): 862 days, "2 years+"
--   D10 created 2023-08-08, first gift 2025-06-01 (the 2026 capital gift is later): 663 days, "1 - 2 years"
--   every other new donor gave the day they were created: 0, "Same day"
with expected as (

    select 'D01' as person_id, 0 as days_to_first_gift, 'Same day' as time_to_first_gift_band
    union all select 'D02', 0, 'Same day'
    union all select 'D03', 0, 'Same day'
    union all select 'D04', 0, 'Same day'
    union all select 'D05', 862, '2 years+'
    union all select 'D06', 0, 'Same day'
    union all select 'D09', 0, 'Same day'
    union all select 'D10', 663, '1 - 2 years'

)

select coalesce(expected.person_id, acquisition.person_id) as person_id
from expected
full outer join {{ ref('pocore__cohort__person_acquisition') }} as acquisition
    on acquisition.person_id = expected.person_id
where expected.person_id is null
   or acquisition.person_id is null
   or acquisition.days_to_first_gift is distinct from expected.days_to_first_gift
   or acquisition.time_to_first_gift_band is distinct from expected.time_to_first_gift_band
