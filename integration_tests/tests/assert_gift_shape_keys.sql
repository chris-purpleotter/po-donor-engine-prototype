-- The gift's keys to the shape tables find their rows. Returns failing rows.
--   fiscal year: every individual's gift has its (person_id, fiscal_year) row in pocore__snapshot__person_fiscal_year
--   month-end: a gift has a (person_id, previous_month_end_date) row in pocore__snapshot__person_month_end exactly when its
--   stage_at_gift is a real stage (not not_yet_on_file / before_history), and the stages agree
with

gifts as (select * from {{ ref('pocore__event__gift') }}),

people as (select * from {{ ref('pocore__entity__person') }}),

fiscal_years as (select * from {{ ref('pocore__snapshot__person_fiscal_year') }}),

month_ends as (select * from {{ ref('pocore__snapshot__person_month_end') }})

select gifts.gift_id, 'no fiscal-year row' as problem
from gifts
inner join people on people.person_id = gifts.person_id and people.person_type = 'individual'
left join fiscal_years on fiscal_years.person_id = gifts.person_id and fiscal_years.fiscal_year = gifts.fiscal_year
where fiscal_years.person_id is null

union all

select gifts.gift_id, 'month-end key and stage_at_gift disagree'
from gifts
left join month_ends
    on month_ends.person_id = gifts.person_id and month_ends.month_end_date = gifts.previous_month_end_date
where (month_ends.person_id is null) <> (gifts.stage_at_gift in ('not_yet_on_file', 'before_history'))
   or (month_ends.person_id is not null and month_ends.lifecycle_stage <> gifts.stage_at_gift)
