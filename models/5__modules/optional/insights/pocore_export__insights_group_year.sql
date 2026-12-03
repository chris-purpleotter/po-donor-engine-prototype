{{ config(enabled=pocore_client_config__module_enabled('insights') and pocore_client_config__module_enabled('movement')) }}

{#
  pocore_export__insights_group_year — ONE ROW PER GROUP x MONTH-END x FISCAL YEAR: the dollar
  bridge of pocore__year, for exactly the people in the group at that month-end. For the report's
  "Year by year" tab when someone picks a group (the same group-as-of-a-date as "What happened").

  Membership is fixed at the month-end; every year of those people's giving is shown, before and
  after it. Years before the month-end describe how they got into the group (for a giving-based
  group they are shaped by the rule that picked them); years after are what they did next.

  Each person's status per year is their own (pocore_movement__person__year, the whole file), so a
  group's rows use the same definitions as pocore__year and the bridge balances the same way:
    revenue = last_year_revenue + revenue_upgrade - revenue_downgrade - revenue_lost
              + revenue_new + revenue_reactivated
  Sums and counts only (no person ids); rates are left to the report. Years in which none of the
  group's people gave or stopped have no row.
  Needs modules insights and movement.
#}

with

pocore_group__membership__month as (select * from {{ ref('pocore_group__membership__month') }}),

pocore_movement__person__year as (select * from {{ ref('pocore_movement__person__year') }}),

current_year as (

    select {{ pocore_helpers__fiscal_year(pocore_client_config__as_of_date()) }} as fiscal_year

),

person_years as (

    select
        person_id,
        giving_year,
        amount_given,
        donor_status,
        lag(giving_year)   over (partition by person_id order by giving_year) as previous_year,
        lag(amount_given)  over (partition by person_id order by giving_year) as previous_amount,
        lead(giving_year)  over (partition by person_id order by giving_year) as next_year
    from pocore_movement__person__year

),

-- One row per person x year they gave or stopped: this year's giving and (if they gave last year)
-- last year's. "Stopped" = gave last year, not this year (counted in this year, as in pocore__year).
person_bridge as (

    select
        person_id,
        giving_year                                                      as fiscal_year,
        donor_status,
        amount_given                                                     as amount,
        case when previous_year = giving_year - 1 then previous_amount end as last_year_amount
    from person_years

    union all

    select
        person_years.person_id,
        person_years.giving_year + 1                                     as fiscal_year,
        'Stopped'                                                        as donor_status,
        cast(0 as {{ pocore_helpers__type_money() }})                     as amount,
        person_years.amount_given                                        as last_year_amount
    from person_years
    cross join current_year
    where (person_years.next_year is null or person_years.next_year > person_years.giving_year + 1)
      and person_years.giving_year + 1 <= current_year.fiscal_year

),

members as (

    select
        pocore_group__membership__month.group_id,
        pocore_group__membership__month.month_end_date,
        person_bridge.*,
        -- retained: gave last year and this year
        (person_bridge.donor_status <> 'Stopped' and person_bridge.last_year_amount is not null) as is_retained
    from pocore_group__membership__month
    inner join person_bridge
        on person_bridge.person_id = pocore_group__membership__month.person_id

)

select
    group_id,
    month_end_date,
    fiscal_year,
    count(case when donor_status <> 'Stopped' then 1 end)                                       as total_donors,
    count(case when donor_status = 'New' then 1 end)                                            as new_donors,
    count(case when donor_status = 'Reactivated' then 1 end)                                    as reactivated_donors,
    count(case when donor_status = 'Stopped' then 1 end)                                        as lost_donors,
    count(case when is_retained and amount > last_year_amount then 1 end)                       as upgraded_donors,
    count(case when is_retained and amount = last_year_amount then 1 end)                       as same_donors,
    count(case when is_retained and amount < last_year_amount then 1 end)                       as downgraded_donors,
    coalesce(sum(last_year_amount), 0)                                                          as last_year_revenue,
    coalesce(sum(case when is_retained and amount > last_year_amount
                      then amount - last_year_amount else 0 end), 0)                            as revenue_upgrade,
    coalesce(sum(case when is_retained and amount < last_year_amount
                      then last_year_amount - amount else 0 end), 0)                            as revenue_downgrade,
    coalesce(sum(case when donor_status = 'Stopped' then last_year_amount else 0 end), 0)       as revenue_lost,
    coalesce(sum(case when donor_status = 'New' then amount else 0 end), 0)                     as revenue_new,
    coalesce(sum(case when donor_status = 'Reactivated' then amount else 0 end), 0)             as revenue_reactivated,
    coalesce(sum(case when is_retained then amount else 0 end), 0)                              as revenue_retained,
    coalesce(sum(amount), 0)                                                                    as revenue
from members
group by group_id, month_end_date, fiscal_year
