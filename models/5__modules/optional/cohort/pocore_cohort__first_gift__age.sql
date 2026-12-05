{{ config(enabled=pocore_client_config__module_enabled('cohort')) }}

{#
  pocore_cohort__first_gift__age — ONE ROW PER FIRST-GIFT COHORT x BREAKDOWN x AGE.
  INTERNAL: mixes whole-cohort rows (breakdown_by = 'all') and channel rows; the certified
  pocore__cohort__age and pocore__cohort__age__breakdown each select one kind.

    people_started          donors whose first gift was in cohort_year (the same at every age)
    people_observed         of those, donors who have reached this age
    revenue_to_date         their net giving from the first gift up to this age (observed donors only)
    cap_amount              the 95th percentile of given_to_date among observed donors who gave more
                            than $0, per cohort_year x age, over the WHOLE cohort (every channel
                            shares it). Nearest rank: the smallest value with at least 95% of
                            donors at or below it. Plain window functions, so identical on every
                            warehouse. Fixed at 95 for every client, so values stay comparable.
    capped_revenue_to_date  the same with each donor capped at cap_amount (never the total)
    people_gave_again       observed donors with another qualifying gift by this age
    value_index             the row's capped value per donor / the whole cohort's (always 1 on
                            the 'all' rows; above 1 = a channel worth more than the average donor)

  Cost columns (paid_*, cost_per_new_person, paid_value_to_date, return_per_dollar): filled when the
  client gives a per-person acquisition_cost or a spend_model, otherwise typed nulls. The per-person
  cost comes from pocore_cohort__person__acquisition_cost. "Paid" donors are those with
  acquisition_cost > 0; cost_per_new_person is their total cost / their number, and
  return_per_dollar = paid_value_to_date / cost_per_new_person.

  Input: pocore_cohort__person__first_gift_age (one row per donor x age).
#}

{%- set cap_percentile = 95 -%}
{%- set has_cost = pocore_client_config__has_people_extra('acquisition_cost') or var('spend_model', none) is not none -%}
{%- set float = dbt.type_float() -%}

with

pocore_cohort__person__first_gift_age as (select * from {{ ref('pocore_cohort__person__first_gift_age') }}),

-- Each donor x age row appears twice: once in the whole cohort (breakdown_by = 'all') and once
-- under its acquisition channel.
person_ages_by_breakdown as (

    select cohort_year, 'all' as breakdown_by, 'all' as breakdown_value,
           person_id, age_months, given_to_date, gave_again, is_observed, acquisition_cost
    from pocore_cohort__person__first_gift_age
    union all
    select cohort_year, 'acquisition_channel' as breakdown_by, acquisition_channel as breakdown_value,
           person_id, age_months, given_to_date, gave_again, is_observed, acquisition_cost
    from pocore_cohort__person__first_gift_age

),

-- The cap is per cohort_year x age over the WHOLE cohort (not per channel), from observed donors
-- who gave more than $0. Rank them by given_to_date, smallest first.
observed_values_ranked as (

    select
        cohort_year,
        age_months,
        given_to_date,
        row_number() over (partition by cohort_year, age_months order by given_to_date) as value_rank,
        count(*) over (partition by cohort_year, age_months)                            as donors_above_zero
    from pocore_cohort__person__first_gift_age
    where is_observed and given_to_date > 0

),

caps as (

    select
        cohort_year,
        age_months,
        -- nearest rank: the smallest value whose rank reaches 95% of donors, i.e.
        -- value_rank / donors_above_zero >= 0.95, written as integers to avoid float rounding
        min(case when value_rank * 100 >= {{ cap_percentile }} * donors_above_zero then given_to_date end) as cap_amount
    from observed_values_ranked
    group by cohort_year, age_months

),

capped as (

    select
        person_ages_by_breakdown.*,
        caps.cap_amount,
        -- values above the cap are lowered to it. No cap (nobody above $0 yet): the value stands;
        -- $0 and net-negative donors are below any cap, so untouched
        case when caps.cap_amount is not null and person_ages_by_breakdown.given_to_date > caps.cap_amount
             then caps.cap_amount else person_ages_by_breakdown.given_to_date end      as capped_given_to_date
    from person_ages_by_breakdown
    left join caps
        on  caps.cohort_year = person_ages_by_breakdown.cohort_year
        and caps.age_months  = person_ages_by_breakdown.age_months

),

-- Sums per cohort x breakdown x age. Giving is summed over OBSERVED donors only (an unobserved
-- donor's window is still open); people_started counts everyone.
totals as (

    select
        cohort_year, breakdown_by, breakdown_value, age_months,
        max(cap_amount)                                                                   as cap_amount,  -- one value per cohort x age; max just carries it
        count(*)                                                                          as people_started,
        count(case when is_observed then 1 end)                                           as people_observed,
        coalesce(sum(case when is_observed then given_to_date end), 0)                    as revenue_to_date,
        coalesce(sum(case when is_observed then capped_given_to_date end), 0)             as capped_revenue_to_date,
        count(case when is_observed and gave_again then 1 end)                            as people_gave_again,
        count(case when acquisition_cost > 0 then 1 end)                                  as paid_people_started,
        sum(case when acquisition_cost > 0 then acquisition_cost end)                     as paid_acquisition_cost,
        count(case when is_observed and acquisition_cost > 0 then 1 end)                  as paid_people_observed,
        coalesce(sum(case when is_observed and acquisition_cost > 0 then given_to_date end), 0) as paid_revenue_to_date
    from capped
    group by cohort_year, breakdown_by, breakdown_value, age_months

),

-- Per-donor rates: divide by observed donors (by all paid donors for cost_per_new_person).
rates as (

    select
        totals.*,
        case when people_observed > 0
             then cast(revenue_to_date as {{ float }}) / people_observed end              as value_to_date,
        case when people_observed > 0
             then cast(capped_revenue_to_date as {{ float }}) / people_observed end       as capped_value_to_date,
        case when people_observed > 0
             then cast(people_gave_again as {{ float }}) / people_observed end            as second_gift_rate,
        cast(paid_acquisition_cost as {{ float }}) / nullif(paid_people_started, 0)       as cost_per_new_person,
        case when paid_people_observed > 0
             then cast(paid_revenue_to_date as {{ float }}) / paid_people_observed end    as paid_value_to_date
    from totals

)

select
    'first_gift'                                                                          as cohort_type,
    rates.cohort_year,
    rates.breakdown_by,
    rates.breakdown_value,
    rates.age_months,
    rates.people_started,
    rates.people_observed,
    rates.revenue_to_date,
    rates.value_to_date,
    rates.cap_amount,
    rates.capped_revenue_to_date,
    rates.capped_value_to_date,
    whole_cohort.capped_value_to_date                                                     as cohort_capped_value_to_date,
    rates.capped_value_to_date / nullif(whole_cohort.capped_value_to_date, 0)             as value_index,
    rates.people_gave_again,
    rates.second_gift_rate,
    {%- if has_cost %}
    rates.paid_people_started,
    rates.paid_people_observed,
    rates.paid_revenue_to_date,
    rates.cost_per_new_person,
    rates.paid_value_to_date,
    rates.paid_value_to_date / nullif(rates.cost_per_new_person, 0)                       as return_per_dollar
    {%- else %}
    cast(null as {{ dbt.type_int() }})                                                    as paid_people_started,
    cast(null as {{ dbt.type_int() }})                                                    as paid_people_observed,
    cast(null as {{ float }})                                                             as paid_revenue_to_date,
    cast(null as {{ float }})                                                             as cost_per_new_person,
    cast(null as {{ float }})                                                             as paid_value_to_date,
    cast(null as {{ float }})                                                             as return_per_dollar
    {%- endif %}
-- self-join to the same cohort x age's 'all' row, for the value index
from rates
inner join rates as whole_cohort
    on  whole_cohort.cohort_year  = rates.cohort_year
    and whole_cohort.age_months   = rates.age_months
    and whole_cohort.breakdown_by = 'all'
