{%- set has_cost = pocore_client_config__has_people_extra('acquisition_cost') or var('spend_model', none) is not none -%}
{{ config(enabled=pocore_client_config__module_enabled('cohort') and has_cost) }}

{#
  pocore__channel__payback — ONE ROW PER ACQUISITION CHANNEL x RECRUITING YEAR (v0.17.0).
  "Did recruiting through this channel pay for itself, and how fast?" Dollars next to dollars, and only
  finished numbers: a number either covers every donor in the row, or it is null ("not yet").

    acquisition_channel   people.acquisition_channel ('unknown' when empty)
    recruiting_year       fiscal year of the donors' first gift (the cohort_year elsewhere)
    new_donors            new donors with a recruitment cost (paid_people_started elsewhere)
    cost_per_new_donor    their recruitment cost / new_donors (the channel's spend that year / its new
                          donors that year, or the client's own per-person cost)
    raised_per_donor_3m, _6m, _12m, _24m
                          everything they gave (one-time and monthly, refunds subtracted) from their first
                          gift up to 3 / 6 / 12 / 24 months after it, / new_donors. Null until EVERY donor
                          in the row has reached that month.
    payback_months        the first month (counted from the first gift, month 1 = the month after it
                          starts) by which raised per donor reached cost per new donor. Null = not paid back
                          in the months finished so far.
    months_finished       how many months every donor in the row has reached (up to 60): how far the row
                          can be judged. payback_months null with months_finished 60 = not paid back in 5 years.

  Month k for a donor is [first gift date, first gift date + k months): the same windows as the cohort
  tables' value_to_date, so raised_per_donor_12m here = paid_value_to_date at age 12 there for a
  finished row. Before the cost of looking after donors. Individuals only, KPI-eligible gifts only.
#}

{%- set max_months = 60 -%}
{%- set float = dbt.type_float() -%}
{%- set as_of = pocore_client_config__as_of_date() -%}

with

pocore_foundation__gift as (select * from {{ ref('pocore_foundation__gift') }}),

pocore_foundation__person as (select * from {{ ref('pocore_foundation__person') }}),

pocore_cohort__person__acquisition_cost as (select * from {{ ref('pocore_cohort__person__acquisition_cost') }}),

paid_donors as (

    select
        pocore_cohort__person__acquisition_cost.person_id,
        pocore_cohort__person__acquisition_cost.acquisition_channel,
        pocore_cohort__person__acquisition_cost.acquisition_cost
    from pocore_cohort__person__acquisition_cost
    inner join pocore_foundation__person
        on pocore_foundation__person.person_id = pocore_cohort__person__acquisition_cost.person_id
    where pocore_foundation__person.person_type = 'individual'
      and pocore_cohort__person__acquisition_cost.acquisition_cost > 0

),

eligible_gifts as (

    select
        pocore_foundation__gift.person_id,
        pocore_foundation__gift.gift_date,
        pocore_foundation__gift.amount,
        pocore_foundation__gift.is_first_gift
    from pocore_foundation__gift
    inner join paid_donors
        on paid_donors.person_id = pocore_foundation__gift.person_id
    where pocore_foundation__gift.is_kpi_eligible
      and pocore_foundation__gift.gift_date <= {{ as_of }}

),

first_gifts as (

    select person_id, min(gift_date) as first_gift_date
    from eligible_gifts
    where is_first_gift
    group by person_id

),

donors as (

    select
        paid_donors.person_id,
        paid_donors.acquisition_channel,
        paid_donors.acquisition_cost,
        first_gifts.first_gift_date,
        {{ pocore_helpers__fiscal_year('first_gifts.first_gift_date') }}            as recruiting_year
    from paid_donors
    inner join first_gifts
        on first_gifts.person_id = paid_donors.person_id

),

-- which month since the first gift each gift falls in: month k = [first, first + k months)
gift_months as (

    select
        donors.acquisition_channel,
        donors.recruiting_year,
        eligible_gifts.amount,
        case
            when eligible_gifts.gift_date
                 >= cast({{ dbt.dateadd('month', dbt.datediff('donors.first_gift_date', 'eligible_gifts.gift_date', 'month'), 'donors.first_gift_date') }} as date)
                then {{ dbt.datediff('donors.first_gift_date', 'eligible_gifts.gift_date', 'month') }} + 1
            else {{ dbt.datediff('donors.first_gift_date', 'eligible_gifts.gift_date', 'month') }}
        end                                                                          as month_number
    from eligible_gifts
    inner join donors
        on donors.person_id = eligible_gifts.person_id
    where eligible_gifts.gift_date >= donors.first_gift_date

),

monthly as (

    select acquisition_channel, recruiting_year, month_number, sum(amount) as raised
    from gift_months
    where month_number between 1 and {{ max_months }}
    group by acquisition_channel, recruiting_year, month_number

),

rows_ as (

    select
        acquisition_channel,
        recruiting_year,
        count(*)                                                                     as new_donors,
        sum(acquisition_cost)                                                        as total_cost,
        -- a month is finished for the row when the LAST donor recruited has reached it
        max(first_gift_date)                                                         as last_first_gift_date
    from donors
    group by acquisition_channel, recruiting_year

),

months as (
    select cast(generated_number as {{ dbt.type_int() }}) as month_number
    from ({{ dbt.generate_series(max_months) }}) as series
),

series as (

    select
        rows_.acquisition_channel,
        rows_.recruiting_year,
        months.month_number,
        rows_.new_donors,
        cast(rows_.total_cost as {{ float }}) / rows_.new_donors                      as cost_per_new_donor,
        sum(coalesce(monthly.raised, 0)) over (
            partition by rows_.acquisition_channel, rows_.recruiting_year
            order by months.month_number rows between unbounded preceding and current row)
            / cast(rows_.new_donors as {{ float }})                                  as raised_per_donor,
        -- month k's window ends the day before last_first_gift_date + k months: on or before as_of
        cast({{ dbt.dateadd('month', 'months.month_number', 'rows_.last_first_gift_date') }} as date)
            <= cast({{ dbt.dateadd('day', 1, as_of) }} as date)                      as is_finished
    from rows_
    cross join months
    left join monthly
        on  monthly.acquisition_channel = rows_.acquisition_channel
        and monthly.recruiting_year     = rows_.recruiting_year
        and monthly.month_number        = months.month_number

)

select
    acquisition_channel,
    recruiting_year,
    max(new_donors)                                                                  as new_donors,
    max(cost_per_new_donor)                                                          as cost_per_new_donor,
    {%- for m in [3, 6, 12, 24] %}
    max(case when month_number = {{ m }} and is_finished then raised_per_donor end)  as raised_per_donor_{{ m }}m,
    {%- endfor %}
    min(case when is_finished and raised_per_donor >= cost_per_new_donor then month_number end) as payback_months,
    coalesce(max(case when is_finished then month_number end), 0)                    as months_finished
from series
group by acquisition_channel, recruiting_year
