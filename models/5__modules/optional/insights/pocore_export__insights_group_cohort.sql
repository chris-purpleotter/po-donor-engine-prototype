{{ config(enabled=pocore_client_config__module_enabled('insights') and pocore_client_config__module_enabled('cohort')) }}

{#
  pocore_export__insights_group_cohort — ONE ROW PER GROUP x MONTH-END x FIRST-GIFT COHORT x AGE:
  the first-gift value sums of pocore__cohort__age, for exactly the people in the group at that
  month-end. For the report's "Year by year" tab when someone picks a group.

  Each donor is capped at their WHOLE cohort's cap_amount (pocore_cohort__first_gift__age,
  breakdown_by = 'all'), not a cap recomputed inside the group, so a group's capped value per donor
  is directly comparable with the cohort's. Sums and counts only; per-donor values are left to the
  report (revenue_to_date / people_observed). Not split by channel (too many rows for the report).
  Needs modules insights and cohort.
#}

with

pocore_group__membership__month as (select * from {{ ref('pocore_group__membership__month') }}),

pocore_cohort__person__first_gift_age as (select * from {{ ref('pocore_cohort__person__first_gift_age') }}),

pocore_cohort__first_gift__age as (select * from {{ ref('pocore_cohort__first_gift__age') }}),

caps as (

    select cohort_year, age_months, cap_amount
    from pocore_cohort__first_gift__age
    where breakdown_by = 'all'

),

person_ages as (

    select
        pocore_cohort__person__first_gift_age.person_id,
        pocore_cohort__person__first_gift_age.cohort_year,
        pocore_cohort__person__first_gift_age.age_months,
        pocore_cohort__person__first_gift_age.is_observed,
        pocore_cohort__person__first_gift_age.gave_again,
        pocore_cohort__person__first_gift_age.given_to_date,
        case when caps.cap_amount is not null and pocore_cohort__person__first_gift_age.given_to_date > caps.cap_amount
             then caps.cap_amount else pocore_cohort__person__first_gift_age.given_to_date end   as capped_given_to_date
    from pocore_cohort__person__first_gift_age
    left join caps
        on  caps.cohort_year = pocore_cohort__person__first_gift_age.cohort_year
        and caps.age_months  = pocore_cohort__person__first_gift_age.age_months

)

select
    pocore_group__membership__month.group_id,
    pocore_group__membership__month.month_end_date,
    person_ages.cohort_year,
    person_ages.age_months,
    count(*)                                                                         as people_started,
    count(case when person_ages.is_observed then 1 end)                              as people_observed,
    coalesce(sum(case when person_ages.is_observed then person_ages.given_to_date end), 0)        as revenue_to_date,
    coalesce(sum(case when person_ages.is_observed then person_ages.capped_given_to_date end), 0) as capped_revenue_to_date,
    count(case when person_ages.is_observed and person_ages.gave_again then 1 end)   as people_gave_again
from pocore_group__membership__month
inner join person_ages
    on person_ages.person_id = pocore_group__membership__month.person_id
group by
    pocore_group__membership__month.group_id,
    pocore_group__membership__month.month_end_date,
    person_ages.cohort_year,
    person_ages.age_months
