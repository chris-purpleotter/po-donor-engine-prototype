{#- Always built, whatever the module switch says: the switch turns off only the module's summary tables (DESIGN_foundation_semantic.md, step 2: dbt v2 can't build a project whose metrics sit on a switched-off semantic model). -#}

{#
  pocore_foundation__person__sustainer_month — ONE ROW PER SUSTAINER x MONTH SINCE THEY STARTED.

    start_month    calendar month of the donor's first recurring payment (= month 1)
    month_number   1, 2, 3 ... up to the longest of module__cohort.survival_months and
                   module__cohort.ltv_horizons_months
    gave           at least one real recurring payment that calendar month
    amount         net recurring revenue that month (refunds of recurring gifts subtract)
    is_observed    the month has fully happened (ends on or before as_of)

  Only months that have started by as_of get a row, so a sustainer who started this month
  still counts as a starter (one row, is_observed = false).

  Sustainer = donor-level, not schedule-level: a donor who stops and restarts (a new
  schedule) keeps their original start; their later payments count as "still giving".
  Revenue is recurring payments only (one-time gifts from sustainers are not sustainer LTV).
  Individuals only, KPI-eligible gifts only (consistent with the other metrics).

  Months are counted on the calendar, not from the payment day: a first payment on 28 March makes
  March month 1 and April month 2. Inputs: pocore_foundation__gift, pocore_foundation__person.
#}

{#- the longest horizon anyone asks for: survival_months and ltv_horizons_months are both lists -#}
{%- set max_months = (pocore_client_config__module('cohort').survival_months + pocore_client_config__module('cohort').ltv_horizons_months) | max -%}

with

pocore_foundation__gift as (select * from {{ ref('pocore_foundation__gift') }}),

pocore_foundation__person as (select * from {{ ref('pocore_foundation__person') }}),

-- Recurring gifts and recurring refunds of individuals, up to as_of, tagged with their calendar
-- month. is_payment = a real payment (not a refund, more than $0).
recurring_gifts as (

    select
        pocore_foundation__gift.person_id,
        cast({{ dbt.date_trunc('month', 'pocore_foundation__gift.gift_date') }} as date)   as month_start,
        pocore_foundation__gift.amount,
        (not pocore_foundation__gift.is_refund and pocore_foundation__gift.amount > 0)   as is_payment
    from pocore_foundation__gift
    inner join pocore_foundation__person
        on pocore_foundation__person.person_id = pocore_foundation__gift.person_id
    where pocore_foundation__gift.gift_type = 'recurring'
      and pocore_foundation__gift.is_kpi_eligible
      and pocore_foundation__person.person_type = 'individual'
      and pocore_foundation__gift.gift_date <= {{ pocore_client_config__as_of_date() }}

),

-- One row per sustainer: the month of their first real recurring payment (month 1). A refund
-- alone never starts anyone.
starts as (

    select person_id, min(month_start) as start_month
    from recurring_gifts
    where is_payment
    group by person_id

),

-- One row per sustainer x calendar month with any recurring activity: net amount (refunds
-- subtract) and the number of real payments.
gift_months as (

    select
        person_id,
        month_start,
        sum(amount)                                   as amount,
        count(case when is_payment then 1 end)        as payments
    from recurring_gifts
    group by person_id, month_start

),

-- 1 .. max_months
month_numbers as (

    select cast(generated_number as {{ dbt.type_int() }}) as month_number
    from ({{ dbt.generate_series(max_months) }}) as series

),

-- Every sustainer x month number, with that month's first day: month n starts n - 1 months after
-- start_month. Months after as_of are dropped in the final where clause.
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
    -- month n is over when the first day of the NEXT month is at most the day after as_of
    -- (i.e. the month's last day is on or before as_of)
    cast({{ dbt.dateadd('month', 1, 'sustainer_months.month_start') }} as date)
        <= cast({{ dbt.dateadd('day', 1, pocore_client_config__as_of_date()) }} as date)          as is_observed
from sustainer_months
left join gift_months
    on  gift_months.person_id    = sustainer_months.person_id
    and gift_months.month_start = sustainer_months.month_start
-- only months that have started by as_of (the current month is kept, is_observed = false)
where sustainer_months.month_start <= {{ pocore_client_config__as_of_date() }}
