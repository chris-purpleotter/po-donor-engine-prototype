{{ config(enabled=pocore_client_config__module_enabled('movement')) }}
{#
  pocore__year — ONE ROW PER FISCAL YEAR (the whole file): the donor movement funnel.

    total_donors = new + second_year + continuing + reactivated + reactivated_second_year
    and it balances:  this year's total = last year's total - lost + new + reactivated
      (retained = second_year + continuing + reactivated_second_year)

  Rates:
    new_donor_retention = second_year / last year's new donors
    overall_retention   = retained / last year's total donors

  Dollar bridge (v0.9.0): the same movement in dollars, and it balances:
    revenue = last_year_revenue + revenue_upgrade - revenue_downgrade - revenue_lost
              + revenue_new + revenue_reactivated
    revenue_retained   this year's giving from retained donors (gave last year too)
    revenue_upgrade / revenue_downgrade   how much more / less retained donors gave than last year
                       (upgraded / same / downgraded_donors count them; they add up to retained)
    revenue_lost       last year's giving from donors who didn't give this year
    dollar_retention   revenue_retained / last_year_revenue: of every $1 last year's donors gave,
                       how much the same people gave this year. New and reactivated donors excluded.
  Same period (v0.12.0), for comparing a year in progress fairly:
    same_period_end_date   the as_of date moved into this fiscal year (as_of itself for the current year)
    same_period_revenue / same_period_donors   giving / donors from the start of the year to that date
    last_year_same_period_revenue / _donors     the same for the year before
    In the current year same_period_revenue = revenue: compare it with last_year_same_period_revenue,
    not last_year_revenue (a whole year).
  Flags:
    is_partial_year   the current fiscal year (year to date)
    has_full_history  5+ years of data before it, so New/Reactivated are reliable
                      (early years of any dataset over-count "New")

  Input: pocore_movement__person__year (one row per person x year they gave, with donor_status).
  Years are compared by joining that table to itself on fiscal_year - 1 (retained, lost); the
  last_year_* columns are lag() over the year rows.
#}

with

pocore_movement__person__year as (select * from {{ ref('pocore_movement__person__year') }}),

person_years as (

    select
        person_id,
        giving_year                         as fiscal_year,
        cohort_year,
        gifts,
        amount_given,
        amount_given_same_period,
        gave_same_period,
        previous_giving_year,
        donor_status,
        years_lapsed_before_reactivation
    from pocore_movement__person__year

),

-- The first year anyone gave and the current fiscal year (as_of's).
bounds as (

    select
        min(fiscal_year)                     as first_year,
        {{ pocore_helpers__fiscal_year(pocore_client_config__as_of_date()) }}    as current_year
    from person_years

),

-- Every year from the first gift to the current year (including years nobody gave).
years as (

    -- cast: dbt.generate_series yields decimals on some warehouses (BigQuery)
    select cast(bounds.first_year + (series.generated_number - 1) as {{ dbt.type_int() }}) as fiscal_year,
           bounds.first_year, bounds.current_year
    from ({{ dbt.generate_series(200) }}) as series
    cross join bounds
    where bounds.first_year + (series.generated_number - 1) <= bounds.current_year

),

-- This year's donors by status, and their giving. revenue_returning = everyone but New (it
-- includes Reactivated); same_period_* = giving up to as_of's point in the year.
status_counts as (

    select
        fiscal_year,
        count(*)                                                                   as total_donors,
        count(case when donor_status = 'New' then 1 end)                           as new_donors,
        count(case when donor_status = 'Second year' then 1 end)                   as second_year_donors,
        count(case when donor_status = 'Continuing' then 1 end)                    as continuing_donors,
        count(case when donor_status = 'Reactivated' then 1 end)                   as reactivated_donors,
        count(case when donor_status = 'Reactivated - second year' then 1 end)     as reactivated_second_year_donors,
        sum(amount_given)                                                          as revenue,
        sum(case when donor_status = 'New' then amount_given else 0 end)           as revenue_new,
        sum(case when donor_status <> 'New' then amount_given else 0 end)          as revenue_returning,
        sum(case when donor_status = 'Reactivated' then amount_given else 0 end)   as revenue_reactivated,
        sum(amount_given_same_period)                                              as same_period_revenue,
        count(case when gave_same_period then 1 end)                               as same_period_donors
    from person_years
    group by fiscal_year

),

-- Retained = gave last year and this year (Second year, Continuing, Reactivated - second year):
-- compare each retained donor's giving with their own giving last year.
retained as (

    select
        this_year.fiscal_year,
        sum(this_year.amount_given)                                                         as revenue_retained,
        sum(case when this_year.amount_given > last_year.amount_given
                 then this_year.amount_given - last_year.amount_given else 0 end)           as revenue_upgrade,
        sum(case when this_year.amount_given < last_year.amount_given
                 then last_year.amount_given - this_year.amount_given else 0 end)           as revenue_downgrade,
        count(case when this_year.amount_given > last_year.amount_given then 1 end)         as upgraded_donors,
        count(case when this_year.amount_given = last_year.amount_given then 1 end)         as same_donors,
        count(case when this_year.amount_given < last_year.amount_given then 1 end)         as downgraded_donors
    from person_years as this_year
    inner join person_years as last_year
        on  last_year.person_id   = this_year.person_id
        and last_year.fiscal_year = this_year.fiscal_year - 1
    group by this_year.fiscal_year

),

-- Lost = gave last year, not this year (counted in this year).
lost as (

    select
        last_year.fiscal_year + 1           as fiscal_year,
        count(*)                            as lost_donors,
        sum(last_year.amount_given)         as revenue_lost
    from person_years as last_year
    left join person_years as this_year
        on  this_year.person_id    = last_year.person_id
        and this_year.fiscal_year = last_year.fiscal_year + 1
    where this_year.person_id is null
    group by last_year.fiscal_year + 1

),

-- One row per year, every count and amount filled with 0 when nothing happened.
assembled as (

    select
        years.fiscal_year,
        coalesce(status_counts.total_donors, 0)                    as total_donors,
        coalesce(status_counts.new_donors, 0)                      as new_donors,
        coalesce(status_counts.second_year_donors, 0)              as second_year_donors,
        coalesce(status_counts.continuing_donors, 0)               as continuing_donors,
        coalesce(status_counts.reactivated_donors, 0)              as reactivated_donors,
        coalesce(status_counts.reactivated_second_year_donors, 0)  as reactivated_second_year_donors,
        coalesce(lost.lost_donors, 0)                     as lost_donors,
        coalesce(status_counts.revenue, 0)                         as revenue,
        coalesce(status_counts.revenue_new, 0)                     as revenue_new,
        coalesce(status_counts.revenue_returning, 0)               as revenue_returning,
        coalesce(status_counts.revenue_reactivated, 0)             as revenue_reactivated,
        coalesce(retained.revenue_retained, 0)                     as revenue_retained,
        coalesce(retained.revenue_upgrade, 0)                      as revenue_upgrade,
        coalesce(retained.revenue_downgrade, 0)                    as revenue_downgrade,
        coalesce(lost.revenue_lost, 0)                             as revenue_lost,
        coalesce(retained.upgraded_donors, 0)                      as upgraded_donors,
        coalesce(retained.same_donors, 0)                          as same_donors,
        coalesce(retained.downgraded_donors, 0)                    as downgraded_donors,
        coalesce(status_counts.same_period_revenue, 0)             as same_period_revenue,
        coalesce(status_counts.same_period_donors, 0)              as same_period_donors,
        cast({{ dbt.dateadd('year', '(years.fiscal_year - years.current_year)', pocore_client_config__as_of_date()) }} as date) as same_period_end_date,
        (years.fiscal_year = years.current_year)               as is_partial_year,
        (years.fiscal_year - years.first_year >= 5)            as has_full_history
    from years
    left join status_counts on status_counts.fiscal_year = years.fiscal_year
    left join retained      on retained.fiscal_year = years.fiscal_year
    left join lost          on lost.fiscal_year = years.fiscal_year

)

-- Add last year's figures (the previous row; years are consecutive, so lag = fiscal_year - 1) and
-- the rates built on them. Null in the first year.
select
    assembled.*,
    lag(assembled.total_donors) over (order by assembled.fiscal_year)                            as last_year_total_donors,
    -- denominators as columns, so BI tools can pool retention over several years:
    -- sum(second_year_donors) / sum(last_year_new_donors)
    lag(assembled.new_donors) over (order by assembled.fiscal_year)                              as last_year_new_donors,
    case when lag(assembled.new_donors) over (order by assembled.fiscal_year) > 0
         then cast(assembled.second_year_donors as {{ dbt.type_float() }})
              / lag(assembled.new_donors) over (order by assembled.fiscal_year) end              as new_donor_retention,
    -- retained / last year's total donors (retained = second_year + continuing + reactivated_second_year)
    case when lag(assembled.total_donors) over (order by assembled.fiscal_year) > 0
         then cast(assembled.second_year_donors + assembled.continuing_donors + assembled.reactivated_second_year_donors as {{ dbt.type_float() }})
              / lag(assembled.total_donors) over (order by assembled.fiscal_year) end            as overall_retention,
    lag(assembled.revenue) over (order by assembled.fiscal_year)                                 as last_year_revenue,
    case when lag(assembled.revenue) over (order by assembled.fiscal_year) > 0
         then cast(assembled.revenue_retained as {{ dbt.type_float() }})
              / lag(assembled.revenue) over (order by assembled.fiscal_year) end                 as dollar_retention,
    lag(assembled.same_period_revenue) over (order by assembled.fiscal_year)                     as last_year_same_period_revenue,
    lag(assembled.same_period_donors) over (order by assembled.fiscal_year)                      as last_year_same_period_donors
from assembled
