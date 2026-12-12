{{ config(enabled=pocore_client_config__module_enabled('cohort')) }}

{#
  pocore_cohort__sustainer__age — ONE ROW PER SUSTAINER COHORT x BREAKDOWN x MONTH OF LIFE.
  INTERNAL: mixes whole-cohort rows (breakdown_by = 'all') and channel rows; the certified
  pocore__cohort__age and pocore__cohort__age__breakdown each select one kind.

    cohort_year        fiscal year of the first recurring payment
    age_months         1 = the month of the first recurring payment, 2 = the next month ...
                       up to the longest of module__cohort.survival_months / ltv_horizons_months
    sustainers_started cohort size (the same on every age row: a cohort-level count, don't sum it over ages)
    sustainers_observed  starters who have REACHED this month (the month has fully happened)
    sustainers_giving  observed starters who made a recurring payment this month
    revenue            net recurring revenue this month from observed starters
    survival_rate      sustainers_giving / sustainers_observed
    ltv_to_date        sum over months 1..age of (revenue / observed): average recurring revenue
                       per starter through this month. Null when nobody has reached it.

  Cost columns (paid_*, cost_per_new_sustainer, paid_ltv_to_date): filled when the client gives a
  per-person acquisition_cost or a spend_model, otherwise typed nulls. The per-person cost comes
  from pocore_foundation__person__acquisition. "Paid" starters are those with acquisition_cost > 0;
  cost_per_new_sustainer is their total cost / their number. (Return per $1 is worked out in
  macros/sql/pocore_sql__cohort_age.sql.)

  Input: pocore_foundation__person__sustainer_month (one row per sustainer x month since they started).
#}

{%- set max_months = (pocore_client_config__module('cohort').survival_months + pocore_client_config__module('cohort').ltv_horizons_months) | max -%}
{%- set has_cost = pocore_client_config__has_people_extra('acquisition_cost') or var('spend_model', none) is not none -%}
{%- set float = dbt.type_float() -%}

with

pocore_foundation__person as (select * from {{ ref('pocore_foundation__person') }}),

pocore_foundation__person__sustainer_month as (select * from {{ ref('pocore_foundation__person__sustainer_month') }}),

pocore_foundation__person__acquisition as (select * from {{ ref('pocore_foundation__person__acquisition') }}),

-- Every person's channel and acquisition cost. The cost comes from
-- pocore_foundation__person__acquisition: the client's per-person cost, or else the channel's
-- spend that fiscal year / its new donors that year. (Individuals only: the inner join below
-- keeps only sustainers, who are individuals already.)
people as (

    select
        pocore_foundation__person.person_id,
        coalesce(pocore_foundation__person.acquisition_channel, 'unknown')  as acquisition_channel,
        {%- if has_cost %}
        pocore_foundation__person__acquisition.acquisition_cost            as acquisition_cost
        {%- else %}
        cast(null as {{ float }})                                           as acquisition_cost
        {%- endif %}
    from pocore_foundation__person
    left join pocore_foundation__person__acquisition
        on pocore_foundation__person__acquisition.person_id = pocore_foundation__person.person_id

),

-- Sustainer x month rows with the person's channel and cost. (The month_number filter repeats the
-- person model's own limit.)
sustainer_months_with_cost as (

    select pocore_foundation__person__sustainer_month.*, people.acquisition_channel, people.acquisition_cost
    from pocore_foundation__person__sustainer_month
    inner join people
        on people.person_id = pocore_foundation__person__sustainer_month.person_id
    where pocore_foundation__person__sustainer_month.month_number <= {{ max_months }}

),

-- Each sustainer x month row appears twice: once in the whole cohort (breakdown_by = 'all') and
-- once under its acquisition channel.
sustainer_months_by_breakdown as (

    select start_year as cohort_year, 'all' as breakdown_by, 'all' as breakdown_value,
           person_id, month_number, gave, amount, is_observed, acquisition_cost
    from sustainer_months_with_cost
    union all
    select start_year as cohort_year, 'acquisition_channel' as breakdown_by, acquisition_channel as breakdown_value,
           person_id, month_number, gave, amount, is_observed, acquisition_cost
    from sustainer_months_with_cost

),

-- Cohort size: every sustainer has a month 1 row, so counting month 1 counts each starter once.
starters as (

    select
        cohort_year, breakdown_by, breakdown_value,
        count(*)                                                       as sustainers_started,
        count(case when acquisition_cost > 0 then 1 end)               as paid_sustainers_started,
        sum(case when acquisition_cost > 0 then acquisition_cost end)  as paid_acquisition_cost
    from sustainer_months_by_breakdown
    where month_number = 1
    group by cohort_year, breakdown_by, breakdown_value

),

-- Per cohort x breakdown x month of life: counts and revenue over OBSERVED rows only (a month
-- that is not over yet would understate giving).
months as (

    select
        cohort_year, breakdown_by, breakdown_value, month_number as age_months,
        count(case when is_observed then 1 end)                                       as sustainers_observed,
        count(case when is_observed and gave then 1 end)                              as sustainers_giving,
        coalesce(sum(case when is_observed then amount end), 0)                       as revenue,
        count(case when is_observed and acquisition_cost > 0 then 1 end)              as paid_sustainers_observed,
        coalesce(sum(case when is_observed and acquisition_cost > 0 then amount end), 0) as paid_revenue
    from sustainer_months_by_breakdown
    group by cohort_year, breakdown_by, breakdown_value, month_number

),

-- Revenue per observed starter in each month: the terms that add up to ltv_to_date.
per_month as (

    select
        months.*,
        case when months.sustainers_observed > 0
             then cast(months.revenue as {{ float }}) / months.sustainers_observed end           as revenue_per_observed,
        case when months.paid_sustainers_observed > 0
             then cast(months.paid_revenue as {{ float }}) / months.paid_sustainers_observed end as paid_revenue_per_observed
    from months

)

select
    'first_recurring'                                                            as cohort_type,
    per_month.cohort_year,
    per_month.breakdown_by,
    per_month.breakdown_value,
    per_month.age_months,
    starters.sustainers_started,
    per_month.sustainers_observed,
    per_month.sustainers_giving,
    case when per_month.sustainers_observed > 0
         then cast(per_month.sustainers_giving as {{ float }}) / per_month.sustainers_observed end as survival_rate,
    per_month.revenue,
    -- observation is monotone (reaching month N means months 1..N-1 were reached), so when
    -- month N is observed every earlier term exists
    case when per_month.sustainers_observed > 0
         then sum(per_month.revenue_per_observed) over (
                  partition by per_month.cohort_year, per_month.breakdown_by, per_month.breakdown_value
                  order by per_month.age_months rows between unbounded preceding and current row) end as ltv_to_date,
    {%- if has_cost %}
    starters.paid_sustainers_started,
    per_month.paid_sustainers_observed,
    per_month.paid_revenue,
    cast(starters.paid_acquisition_cost as {{ float }}) / nullif(starters.paid_sustainers_started, 0) as cost_per_new_sustainer,
    case when per_month.paid_sustainers_observed > 0
         then sum(per_month.paid_revenue_per_observed) over (
                  partition by per_month.cohort_year, per_month.breakdown_by, per_month.breakdown_value
                  order by per_month.age_months rows between unbounded preceding and current row) end as paid_ltv_to_date
    {%- else %}
    cast(null as {{ dbt.type_int() }})                                           as paid_sustainers_started,
    cast(null as {{ dbt.type_int() }})                                           as paid_sustainers_observed,
    cast(null as {{ float }})                                                    as paid_revenue,
    cast(null as {{ float }})                                                    as cost_per_new_sustainer,
    cast(null as {{ float }})                                                    as paid_ltv_to_date
    {%- endif %}
from per_month
inner join starters
    on  starters.cohort_year     = per_month.cohort_year
    and starters.breakdown_by    = per_month.breakdown_by
    and starters.breakdown_value = per_month.breakdown_value
