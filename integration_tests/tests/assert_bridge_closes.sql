-- The dollar bridge adds up: every person-year whose amount changed has a bridge_step. Zero rows = pass.
select person_id, fiscal_year, amount_given, last_year_amount_given
from {{ ref('foundation__snapshot__person_fiscal_year') }}
where bridge_step is null
  and amount_given <> coalesce(last_year_amount_given, 0)
