{#- Always built: the cohort module has no switch. -#}
{#
  One row per sustainer (individual) x calendar month since their first recurring payment (month 1), for months
  started by as_of. Donor-level: a stop and restart keeps the original start. Recurring payments only, net of
  recurring refunds; one-time gifts don't count.
#}

{%- set max_months = (pocore_client_config__module('cohort').survival_months + pocore_client_config__module('cohort').ltv_horizons_months) | max -%}

with

pocore__event__gift as (select * from {{ ref('pocore__event__gift') }}),

pocore__entity__person as (select * from {{ ref('pocore__entity__person') }}),

pocore__cohort__person_acquisition as (select * from {{ ref('pocore__cohort__person_acquisition') }}),

recurring_gifts as (

    select
        pocore__event__gift.person_id,
        cast({{ dbt.date_trunc('month', 'pocore__event__gift.gift_date') }} as date)   as month_start,
        pocore__event__gift.amount,
        (not pocore__event__gift.is_refund and pocore__event__gift.amount > 0)   as is_payment
    from pocore__event__gift
    inner join pocore__entity__person
        on pocore__entity__person.person_id = pocore__event__gift.person_id
    where pocore__event__gift.gift_type = 'recurring'
      and pocore__event__gift.is_kpi_eligible
      and pocore__entity__person.person_type = 'individual'

),

-- A refund alone never starts anyone.
starts as (

    select person_id, min(month_start) as start_month
    from recurring_gifts
    where is_payment
    group by person_id

),

gift_months as (

    select
        person_id,
        month_start,
        sum(amount)                                   as amount,
        count(case when is_payment then 1 end)        as payments
    from recurring_gifts
    group by person_id, month_start

),

month_numbers as (

    select cast(generated_number as {{ dbt.type_int() }}) as month_number
    from ({{ dbt.generate_series(max_months) }}) as series

),

-- Calendar months: a first payment on 28 March makes March month 1 and April month 2.
sustainer_months as (

    select
        starts.person_id,
        starts.start_month,
        month_numbers.month_number,
        cast({{ dbt.dateadd('month', '(month_numbers.month_number - 1)', 'starts.start_month') }} as date) as month_start
    from starts
    cross join month_numbers

)

select
    sustainer_months.person_id,
    sustainer_months.start_month,
    {{ pocore_helpers__fiscal_year('sustainer_months.start_month') }}                             as start_year,
    sustainer_months.month_number,
    sustainer_months.month_start,
    coalesce(gift_months.payments, 0) > 0                                         as gave,
    coalesce(gift_months.amount, 0)                                               as amount,
    -- months 1 to this one: sustainer LTV to date
    sum(coalesce(gift_months.amount, 0)) over (
        partition by sustainer_months.person_id order by sustainer_months.month_number
        rows between unbounded preceding and current row)                         as amount_to_date,
    -- what recruiting them cost (their first gift's channel-year), on every month: for value to date / cost
    pocore__cohort__person_acquisition.acquisition_cost,
    -- observed = the month's last day is on or before as_of
    cast({{ dbt.dateadd('month', 1, 'sustainer_months.month_start') }} as date)
        <= cast({{ dbt.dateadd('day', 1, pocore_client_config__as_of_date()) }} as date)          as is_observed
from sustainer_months
left join gift_months
    on  gift_months.person_id    = sustainer_months.person_id
    and gift_months.month_start = sustainer_months.month_start
left join pocore__cohort__person_acquisition
    on pocore__cohort__person_acquisition.person_id = sustainer_months.person_id
-- the current month is kept (is_observed = false), so this month's starters count
where sustainer_months.month_start <= {{ pocore_client_config__as_of_date() }}
