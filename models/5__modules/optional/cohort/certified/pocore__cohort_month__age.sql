{{ config(enabled=pocore_client_config__module_enabled('cohort')) }}

{#
  pocore__cohort_month__age — ONE ROW PER MONTHLY-DONOR COHORT (start month) x AGE (v0.12.0).
  The cohort "wedge": the first_recurring rows of pocore__cohort__age, with cohorts by the
  calendar month of the first recurring payment instead of the fiscal year. Pivot age_months
  across and cohort_month down; each cohort has one fewer finished month than the one before.

    cohort_type       always 'first_recurring' (kept so the filter reads like pocore__cohort__age)
    cohort_month      first day of the month of the donor's first recurring payment
    cohort_year       its fiscal year (the cohort_year of pocore__cohort__age)
    age_months        1 = that month, 2 = the next ... (only months that are over: no partial cells)
    people_started    cohort size (repeated on every age row: don't sum over ages)
    people_observed   starters who have reached this month (= people_started: every row is finished)
    people_giving     of those, made a recurring payment that calendar month
    survival_rate     people_giving / people_observed
    revenue           net recurring revenue that month
    value_to_date     sum over months 1..age of revenue / people_observed (recurring LTV per starter)
    has_full_history  as pocore__cohort__age: the cohort's fiscal year is 5+ years after the first
                      year of data. Earlier cohorts can hold long-time donors whose real start
                      predates the data (the first months of data are the worst).

  Same person x month rows as the yearly table (pocore_foundation__person__sustainer_month), so for any
  fiscal year and age the monthly cohorts add up to the yearly one. "Giving" means a payment that
  calendar month: there is no schedule data, so quarterly or annual monthly-donors look like gaps.
  Whole cohorts only: monthly cohorts split by channel are too small to read.

  Inputs: pocore_foundation__person__sustainer_month (the person x month rows) and
  pocore_cohort__first_gift__age (only for the data start year behind has_full_history).
#}

{%- set float = dbt.type_float() -%}

with

pocore_foundation__person__sustainer_month as (select * from {{ ref('pocore_foundation__person__sustainer_month') }}),

pocore_cohort__first_gift__age as (select * from {{ ref('pocore_cohort__first_gift__age') }}),

-- the same data start as pocore__cohort__age's has_full_history
data_start as (
    select min(cohort_year) as first_year
    from pocore_cohort__first_gift__age
    where breakdown_by = 'all'
),

-- Cohort size per start month (every starter has a month 1 row). All of a start month's starters
-- share one fiscal year, so min(start_year) just picks it.
starters as (

    select start_month as cohort_month, min(start_year) as cohort_year, count(*) as people_started
    from pocore_foundation__person__sustainer_month
    where month_number = 1
    group by start_month

),

-- Observed rows only, so every output row is a finished month and people_observed = people_started.
-- (No nullif needed below: a row exists only when people_observed >= 1.)
months as (

    select
        start_month                                                       as cohort_month,
        month_number                                                      as age_months,
        count(*)                                                          as people_observed,
        count(case when gave then 1 end)                                  as people_giving,
        coalesce(sum(amount), 0)                                          as revenue
    from pocore_foundation__person__sustainer_month
    where is_observed
    group by start_month, month_number

)

select
    'first_recurring'                                                     as cohort_type,
    months.cohort_month,
    starters.cohort_year,
    months.age_months,
    starters.people_started,
    months.people_observed,
    months.people_giving,
    cast(months.people_giving as {{ float }}) / months.people_observed     as survival_rate,
    months.revenue,
    -- observation is monotone within a cohort, so months 1..N are all here when N is
    sum(cast(months.revenue as {{ float }}) / months.people_observed) over (
        partition by months.cohort_month
        order by months.age_months rows between unbounded preceding and current row) as value_to_date,
    (starters.cohort_year - data_start.first_year >= 5)                    as has_full_history
from months
inner join starters
    on starters.cohort_month = months.cohort_month
cross join data_start
