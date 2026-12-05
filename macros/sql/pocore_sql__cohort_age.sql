{#
  The SQL behind pocore__cohort__age (breakdown=false: whole cohorts) and
  pocore__cohort__age__breakdown (breakdown=true: by acquisition channel). "Breakdown" here is
  the cohort module's own split of a cohort by channel (breakdown_by / breakdown_value on the
  cohort workings); it has nothing to do with groups.

  ONE ROW = one cohort_type x cohort_year x age_months (x breakdown_by x breakdown_value).
  Stacks the two cohort workings into one table with UNION ALL:
    pocore_cohort__sustainer__age    cohort_type 'first_recurring' (sustainer columns renamed to
                                     the shared people_* / value_* names)
    pocore_cohort__first_gift__age   cohort_type 'first_gift'
  Each working holds both whole-cohort rows (breakdown_by = 'all') and channel rows; the
  `breakdown` flag picks one or the other.

  Both cohort types share one column list. Each column means the same thing for every
  cohort_type; a column that doesn't apply to a cohort_type is null on its rows:
    first_recurring only   people_giving, survival_rate, revenue, paid_revenue (month N)
    first_gift only        revenue_to_date, the capped columns, value_index, people_gave_again,
                           second_gift_rate, paid_revenue_to_date
  Revenue differs by cohort_type and the descriptions say so: recurring payments only for
  first_recurring, all KPI-eligible giving for first_gift.

  has_full_history: the cohort started 5+ years after the first year of data (the rule
  pocore__year uses), so early cohorts that hold people whose real start predates the data are flagged.
#}

{% macro pocore_sql__cohort_age(breakdown) %}
{%- set float = dbt.type_float() -%}
{%- set int = dbt.type_int() -%}
{#- money columns keep the money type on both sides of the union (a float placeholder would turn the real values into floats) -#}
{%- set money = pocore_helpers__type_money() -%}

with

pocore_cohort__sustainer__age as (select * from {{ ref('pocore_cohort__sustainer__age') }}),

pocore_cohort__first_gift__age as (select * from {{ ref('pocore_cohort__first_gift__age') }}),

-- The first cohort year in the data (whole cohorts), for has_full_history.
data_start as (
    select min(cohort_year) as first_year
    from pocore_cohort__first_gift__age
    where breakdown_by = 'all'
),

cohort_rows as (

    -- first_recurring cohorts: nulls where a first_gift-only column doesn't apply
    select
        cohort_type,
        cohort_year,
        age_months,
        {%- if breakdown %}
        breakdown_by,
        breakdown_value,
        {%- endif %}
        sustainers_started                                  as people_started,
        sustainers_observed                                 as people_observed,
        sustainers_giving                                   as people_giving,
        survival_rate,
        revenue,
        ltv_to_date                                         as value_to_date,
        cast(null as {{ money }})                           as revenue_to_date,
        cast(null as {{ money }})                           as cap_amount,
        cast(null as {{ money }})                           as capped_revenue_to_date,
        cast(null as {{ float }})                           as capped_value_to_date,
        {%- if breakdown %}
        cast(null as {{ float }})                           as cohort_capped_value_to_date,
        cast(null as {{ float }})                           as value_index,
        {%- endif %}
        cast(null as {{ int }})                             as people_gave_again,
        cast(null as {{ float }})                           as second_gift_rate,
        paid_sustainers_started                             as paid_people_started,
        paid_sustainers_observed                            as paid_people_observed,
        paid_revenue,
        cast(null as {{ money }})                           as paid_revenue_to_date,
        cost_per_new_sustainer                              as cost_per_new_person,
        paid_ltv_to_date                                    as paid_value_to_date,
        paid_ltv_to_date / nullif(cost_per_new_sustainer, 0) as return_per_dollar
    from pocore_cohort__sustainer__age
    where breakdown_by {{ "<>" if breakdown else "=" }} 'all'

    union all

    -- first_gift cohorts: nulls where a first_recurring-only column doesn't apply
    select
        cohort_type,
        cohort_year,
        age_months,
        {%- if breakdown %}
        breakdown_by,
        breakdown_value,
        {%- endif %}
        people_started,
        people_observed,
        cast(null as {{ int }})                             as people_giving,
        cast(null as {{ float }})                           as survival_rate,
        cast(null as {{ money }})                           as revenue,
        value_to_date,
        revenue_to_date,
        cap_amount,
        capped_revenue_to_date,
        capped_value_to_date,
        {%- if breakdown %}
        cohort_capped_value_to_date,
        value_index,
        {%- endif %}
        people_gave_again,
        second_gift_rate,
        paid_people_started,
        paid_people_observed,
        cast(null as {{ money }})                           as paid_revenue,
        paid_revenue_to_date,
        cost_per_new_person,
        paid_value_to_date,
        return_per_dollar
    from pocore_cohort__first_gift__age
    where breakdown_by {{ "<>" if breakdown else "=" }} 'all'

)

select
    cohort_rows.*,
    (cohort_rows.cohort_year - data_start.first_year >= 5)  as has_full_history
from cohort_rows
cross join data_start
{% endmacro %}
