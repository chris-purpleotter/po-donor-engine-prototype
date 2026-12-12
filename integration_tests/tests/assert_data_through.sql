-- as_of = DATA THROUGH (2026-09-30): nothing dated after it enters the engine. Zero rows = pass.
-- The seeds carry one of each after as_of: gift G018 (2026-10-12), person D11 (created 2026-10-20, no gifts),
-- spend row 2026-10-01. They stay in the input (and the reconciliation counts G018), but no engine table has them.

select 'gift after as_of in the foundation' as problem
from {{ ref('pocore_foundation__gift') }} where gift_date > date '2026-09-30' or gift_id = 'G018'
union all
select 'person created after as_of in the foundation'
from {{ ref('pocore_foundation__person') }} where person_id = 'D11'
union all
select 'spend after as_of in the foundation'
from {{ ref('pocore_foundation__spend') }} where month > date '2026-09-30'
union all
select 'the input lost a row after as_of (it must keep them)'
where (select count(*) from {{ ref('pocore_input__gifts') }} where gift_id = 'G018') <> 1
   or (select count(*) from {{ ref('pocore_input__people') }} where person_id = 'D11') <> 1
union all
select 'is_complete_month wrong: September must be complete, and nothing after it exists'
where (select count(*) from {{ ref('pocore_foundation__date') }}
       where date_day = date '2026-09-15' and is_complete_month) <> 1
   or (select max(date_day) from {{ ref('pocore_foundation__date') }}) <> date '2026-09-30'
