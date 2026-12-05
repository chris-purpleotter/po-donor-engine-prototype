{{ config(enabled=po_core.pocore_client_config__module_enabled('cohort')) }}

-- v0.12.0 monthly-donor wedge (pocore__cohort_month__age). Zero rows = pass.
-- Hand values (as_of = 2026-09-30): the only sustainer, D05, paid $20 in Jul, Aug, Sep 2026.
--   cohort_month 2026-07-01; ages 1-3, all finished; 1 started, 1 giving; value 20, 40, 60.
-- Reconciliation: for every fiscal year x age, the monthly cohorts add up to the first_recurring
-- rows of pocore__cohort__age (people_observed, people_giving, revenue). Months with nobody
-- observed are absent from the monthly table, so those yearly rows must have 0 observed.

with expected as (
    select 1 as age_months, 20.0 as value_to_date union all
    select 2, 40.0 union all
    select 3, 60.0
),

actual as (
    select * from {{ ref('pocore__cohort_month__age') }}
),

hand as (
    select coalesce(actual.age_months, expected.age_months) as age_months, 'hand value' as problem
    from actual
    full outer join expected on expected.age_months = actual.age_months
    where expected.age_months is null
       or actual.age_months is null
       or actual.cohort_month is distinct from cast('2026-07-01' as date)
       or actual.cohort_year is distinct from 2026
       or actual.people_started is distinct from 1
       or actual.people_observed is distinct from 1
       or actual.people_giving is distinct from 1
       or actual.survival_rate is distinct from 1.0
       or abs(actual.revenue - 20) > 0.001
       or abs(actual.value_to_date - expected.value_to_date) > 0.001
),

monthly_by_year as (
    select cohort_year, age_months,
           sum(people_observed) as people_observed, sum(people_giving) as people_giving,
           sum(revenue) as revenue
    from actual
    group by cohort_year, age_months
),

yearly as (
    select cohort_year, age_months, people_observed, people_giving, revenue
    from {{ ref('pocore__cohort__age') }}
    where cohort_type = 'first_recurring'
),

reconcile as (
    select yearly.age_months, 'monthly cohorts do not add up to the year' as problem
    from yearly
    left join monthly_by_year
        on monthly_by_year.cohort_year = yearly.cohort_year
       and monthly_by_year.age_months = yearly.age_months
    where coalesce(monthly_by_year.people_observed, 0) <> yearly.people_observed
       or coalesce(monthly_by_year.people_giving, 0) <> coalesce(yearly.people_giving, 0)
       or abs(coalesce(monthly_by_year.revenue, 0) - coalesce(yearly.revenue, 0)) > 0.001
)

select * from hand
union all select * from reconcile
