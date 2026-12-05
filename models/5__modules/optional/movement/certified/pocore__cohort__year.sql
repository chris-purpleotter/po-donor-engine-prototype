{{ config(enabled=pocore_client_config__module_enabled('movement')) }}
{#
  pocore__cohort__year — ONE ROW PER COHORT TYPE x FIRST-GIFT COHORT x FISCAL YEAR.
  Follows each group of donors (cohort_year = year of their first-ever gift) through the
  following years: how many still gave, and with which annual status.

    cohort_type        'first_gift'      everyone, by the year of their first gift
                       'first_one_time'  (v0.15.0) only people whose first gift was one-time: the
                                         one-time track. Monthly starters give every month, so
                                         including them makes one-time retention look better than
                                         it is. "Gave" is any gift that year: a one-time donor who
                                         later goes monthly counts as still giving.

    cohort_size        donors acquired in cohort_year
    total_donors       cohort members who gave in fiscal_year
                       = new + second_year + continuing + reactivated + reactivated_second_year
    pct_of_cohort      total_donors / cohort_size: the cohort's retention curve
    years_since_acquisition  0 = the acquisition year

  "New" after year 0 = cohort members back after a 5+ year gap (they keep their cohort).
  Each row is one cohort-year; don't add total_donors across years (the same donor gives
  in several years).

  Inputs: pocore_movement__person__year (status per person x year they gave; its cohort_year is
  the year of the first-ever gift) and pocore_foundation__gift (was the first gift recurring?).
#}

with

pocore_movement__person__year as (select * from {{ ref('pocore_movement__person__year') }}),

pocore_foundation__gift as (select * from {{ ref('pocore_foundation__gift') }}),

-- One row per person: did their first gift start a recurring (monthly) donation?
first_gifts as (

    select person_id, (gift_type = 'recurring') as started_monthly
    from pocore_foundation__gift
    where is_first_gift

),

-- Every person x year they gave, tagged with started_monthly.
person_years_all as (

    select
        pocore_movement__person__year.person_id,
        pocore_movement__person__year.giving_year                         as fiscal_year,
        pocore_movement__person__year.cohort_year,
        pocore_movement__person__year.gifts,
        pocore_movement__person__year.amount_given,
        pocore_movement__person__year.previous_giving_year,
        pocore_movement__person__year.donor_status,
        pocore_movement__person__year.years_lapsed_before_reactivation,
        first_gifts.started_monthly
    from pocore_movement__person__year
    left join first_gifts
        on first_gifts.person_id = pocore_movement__person__year.person_id

),

-- Each person-year once per cohort type it belongs to: everyone in 'first_gift', and only
-- one-time starters in 'first_one_time'. (A person with no first-gift row has a null
-- started_monthly and is left out of 'first_one_time'.)
person_years as (

    select 'first_gift' as cohort_type, person_years_all.* from person_years_all
    union all
    select 'first_one_time' as cohort_type, person_years_all.* from person_years_all
    where person_years_all.started_monthly = false

),

-- (Named differently from its column: BigQuery reads `select current_year from current_year`
-- as the whole row, not the column.)
bounds as (
    select {{ pocore_helpers__fiscal_year(pocore_client_config__as_of_date()) }} as current_year
),

-- Everyone gave in their own cohort_year, so the distinct people across a cohort's rows = its size.
cohort_sizes as (

    select cohort_type, cohort_year, count(distinct person_id) as cohort_size
    from person_years
    group by cohort_type, cohort_year

),

-- Every cohort x every year from its acquisition to now (including years nobody gave).
cohort_years as (

    select
        cohort_sizes.cohort_type,
        cohort_sizes.cohort_year,
        cast(cohort_sizes.cohort_year + (series.generated_number - 1) as {{ dbt.type_int() }}) as fiscal_year,
        cohort_sizes.cohort_size,
        bounds.current_year
    from cohort_sizes
    cross join ({{ dbt.generate_series(200) }}) as series
    cross join bounds
    where cohort_sizes.cohort_year + (series.generated_number - 1) <= bounds.current_year

),

-- Cohort members who gave in each fiscal year, by that year's status.
status_counts as (

    select
        cohort_type,
        cohort_year,
        fiscal_year,
        count(*)                                                                   as total_donors,
        count(case when donor_status = 'New' then 1 end)                           as new_donors,
        count(case when donor_status = 'Second year' then 1 end)                   as second_year_donors,
        count(case when donor_status = 'Continuing' then 1 end)                    as continuing_donors,
        count(case when donor_status = 'Reactivated' then 1 end)                   as reactivated_donors,
        count(case when donor_status = 'Reactivated - second year' then 1 end)     as reactivated_second_year_donors,
        sum(amount_given)                                                          as revenue
    from person_years
    group by cohort_type, cohort_year, fiscal_year

)

select
    cohort_years.cohort_type,
    cohort_years.cohort_year,
    cohort_years.fiscal_year,
    cohort_years.fiscal_year - cohort_years.cohort_year                                     as years_since_acquisition,
    cohort_years.cohort_size,
    coalesce(status_counts.total_donors, 0)                                         as total_donors,
    coalesce(status_counts.new_donors, 0)                                           as new_donors,
    coalesce(status_counts.second_year_donors, 0)                                   as second_year_donors,
    coalesce(status_counts.continuing_donors, 0)                                    as continuing_donors,
    coalesce(status_counts.reactivated_donors, 0)                                   as reactivated_donors,
    coalesce(status_counts.reactivated_second_year_donors, 0)                       as reactivated_second_year_donors,
    cast(coalesce(status_counts.total_donors, 0) as {{ dbt.type_float() }}) / cohort_years.cohort_size as pct_of_cohort,
    coalesce(status_counts.revenue, 0)                                              as revenue,
    (cohort_years.fiscal_year = cohort_years.current_year)                                  as is_partial_year
from cohort_years
left join status_counts
    on  status_counts.cohort_type = cohort_years.cohort_type
    and status_counts.cohort_year = cohort_years.cohort_year
    and status_counts.fiscal_year = cohort_years.fiscal_year
