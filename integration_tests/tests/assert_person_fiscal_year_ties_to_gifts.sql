-- pocore__snapshot__person_fiscal_year.amount_given ties to the gifts by fiscal year, refunds included (rule 1: amounts live
-- on events; a shape that carries an amount must sum to the event's number). D09's partial refund in FY2022, a year
-- with no gift, is the case that used to drop out. Zero rows = pass.

with person_years as (
    select fiscal_year, sum(amount_given) as amount_given
    from {{ ref('pocore__snapshot__person_fiscal_year') }}
    group by fiscal_year
),

gift_years as (
    select pocore__event__gift.fiscal_year, sum(pocore__event__gift.amount) as amount_given
    from {{ ref('pocore__event__gift') }} as pocore__event__gift
    inner join (select distinct person_id from {{ ref('pocore__snapshot__person_fiscal_year') }}) as journey_people
        on journey_people.person_id = pocore__event__gift.person_id
    where pocore__event__gift.is_kpi_eligible
    group by pocore__event__gift.fiscal_year
)

select
    coalesce(person_years.fiscal_year, gift_years.fiscal_year) as fiscal_year,
    person_years.amount_given                                  as person_year_amount,
    gift_years.amount_given                                    as gift_amount
from person_years
full outer join gift_years
    on gift_years.fiscal_year = person_years.fiscal_year
where coalesce(person_years.amount_given, 0) <> coalesce(gift_years.amount_given, 0)
{%- if var('fiscal_year_start_month', 1) | int == 1 %}
   -- the hand-worked case (calendar years): D09's refund alone in 2022
   or (person_years.fiscal_year = 2022
       and person_years.amount_given <> -10)
{%- endif %}
