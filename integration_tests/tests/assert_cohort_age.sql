{{ config(enabled=po_core.pocore_client_config__module_enabled('cohort')) }}

-- Hand-calculated sustainer cohorts (as_of = 2026-09-30). Zero rows = pass.
-- Only sustainer: D05 (Face to Face), $20 recurring in Jul, Aug, Sep 2026; acquisition_cost 30.
--   cohort_year 2026; ages 1-3 (Jul-Sep) observed; age 4 (Oct) hasn't started -> no row.
--   survival 1/1 every month; value_to_date 20, 40, 60; cost per new person = 30 / 1 paid = 30;
--   return_per_dollar = 20/30, 40/30, 60/30.
-- D01 has a cost (10) but never paid a recurring gift: must not count as a paid sustainer.
-- The breakdown table has the same rows for breakdown_value 'Face to Face'.

with expected as (
    select 1 as age_months, 20.0 as ltv union all
    select 2, 40.0 union all
    select 3, 60.0
),

-- v0.9.0: generic column names (people_* / value_to_date / return_per_dollar); first-gift rows are
-- checked in assert_first_gift_cohort_age.
actual as (
    select 'all' as breakdown_value, cohort_type, cohort_year, age_months, people_started,
           people_observed, people_giving, survival_rate, value_to_date,
           paid_people_started, cost_per_new_person, paid_value_to_date, return_per_dollar
    from {{ ref('pocore__cohort__age') }}
    where cohort_type = 'first_recurring'
    union all
    select breakdown_value, cohort_type, cohort_year, age_months, people_started,
           people_observed, people_giving, survival_rate, value_to_date,
           paid_people_started, cost_per_new_person, paid_value_to_date, return_per_dollar
    from {{ ref('pocore__cohort__age__breakdown') }}
    where cohort_type = 'first_recurring'
),

wrong as (
    select a.breakdown_value, a.age_months, 'wrong values' as problem
    from actual as a
    left join expected as e on e.age_months = a.age_months
    where e.age_months is null
       or a.cohort_type is distinct from 'first_recurring'
       or a.cohort_year is distinct from 2026
       or a.breakdown_value not in ('all', 'Face to Face')
       or a.people_started is distinct from 1
       or a.people_observed is distinct from 1
       or a.people_giving is distinct from 1
       or a.survival_rate is distinct from 1.0
       or abs(a.value_to_date - e.ltv) > 0.001
       or a.paid_people_started is distinct from 1
       or abs(a.cost_per_new_person - 30) > 0.001
       or abs(a.paid_value_to_date - e.ltv) > 0.001
       or abs(a.return_per_dollar - e.ltv / 30) > 0.001
),

row_counts as (
    select breakdown_value, cast(null as {{ dbt.type_int() }}) as age_months, 'expected 3 rows' as problem
    from actual
    group by breakdown_value
    having count(*) != 3
    union all
    select 'all', null, 'expected 6 rows in total' from (select count(*) as n from actual) as c where c.n != 6
)

select * from wrong
union all select * from row_counts
