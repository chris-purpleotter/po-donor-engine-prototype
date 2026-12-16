-- household_id (optional in people): D01 and D02 share H01 (conform sets it); everyone else is blank in conform, so
-- the engine uses their person_id. Returns failing rows.
select person_id, household_id
from {{ ref('pocore__entity__person') }}
where (person_id in ('D01', 'D02') and household_id <> 'H01')
   or (person_id not in ('D01', 'D02') and household_id <> person_id)
   or household_id is null
