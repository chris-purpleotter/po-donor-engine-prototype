-- The acquisition table's first_monthly_month (from gifts) is month 1 of the sustainer-month table, for everyone.
select coalesce(acquisition.person_id, sustainer_month.person_id) as person_id
from {{ ref('pocore__cohort__person_acquisition') }} as acquisition
full outer join (
    select person_id, start_month from {{ ref('pocore__cohort__person_sustainer_month') }} where month_number = 1
) as sustainer_month
    on sustainer_month.person_id = acquisition.person_id
where (acquisition.first_monthly_month is not null or sustainer_month.person_id is not null)
  and (acquisition.first_monthly_month is distinct from sustainer_month.start_month)
