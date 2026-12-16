{{ config(enabled=pocore_client_config__module_enabled('experiment')) }}

{#
  One row per test x person on a configured test (module__experiment.tests): their side (from the client's
  assignments; the engine never draws the split) and what they did in (assigned_date, assigned_date + window_days].
  Outcome definitions match pocore_rollup__person__month_end_lookahead.
  Rows that aren't complete yet (is_complete false) show partial outcomes.
#}

{%- set tests = pocore_client_config__experiment_tests() -%}
{%- set revenue_cap = var('revenue_cap') -%}
{%- set recurring_active_days = var('recurring_active_days') | int -%}
{%- set as_of = pocore_client_config__as_of_date() -%}

with

pocore_input__experiment_assignment as (select * from {{ ref('pocore_input__experiment_assignment') }}),

pocore__event__gift as (select * from {{ ref('pocore__event__gift') }}),

-- No tests configured: an empty table with the same columns.
tests as (
    {%- if tests | length == 0 %}
    select cast(null as {{ dbt.type_string() }}) as experiment_id, cast(null as {{ dbt.type_string() }}) as measure,
           cast(null as {{ dbt.type_int() }}) as window_days
    where 1 = 0
    {%- else %}
    {%- for t in tests %}
    select {{ pocore_helpers__string_literal(t.id) }} as experiment_id,
           {{ pocore_helpers__string_literal(t.measure) }} as measure,
           cast({{ t.window_days }} as {{ dbt.type_int() }}) as window_days
    {%- if not loop.last %} union all{% endif %}
    {%- endfor %}
    {%- endif %}
),

-- Assignments for a test id that isn't configured are dropped.
assigned as (

    select
        pocore_input__experiment_assignment.experiment_id,
        pocore_input__experiment_assignment.person_id,
        pocore_input__experiment_assignment.arm,
        pocore_input__experiment_assignment.assigned_date,
        tests.measure,
        tests.window_days,
        cast({{ dbt.dateadd('day', 'tests.window_days', 'pocore_input__experiment_assignment.assigned_date') }} as date) as result_date
    from pocore_input__experiment_assignment
    inner join tests
        on tests.experiment_id = pocore_input__experiment_assignment.experiment_id

),

-- Refunds are included as negative amounts.
eligible_gifts as (

    select person_id, gift_date, amount, is_qualifying, is_recurring_payment, is_first_recurring_payment
    from pocore__event__gift
    where is_kpi_eligible

),

-- The window excludes assigned_date itself. retained = a recurring payment in the last
-- recurring_active_days of the window (still paying at the end).
outcomes as (

    select
        assigned.experiment_id,
        assigned.person_id,
        max(case when eligible_gifts.gift_date > assigned.assigned_date
                  and eligible_gifts.gift_date <= assigned.result_date
                  and (   (assigned.measure = 'gave' and eligible_gifts.is_qualifying)
                       or (assigned.measure = 'started_monthly' and eligible_gifts.is_first_recurring_payment)
                       or (assigned.measure = 'retained' and eligible_gifts.is_recurring_payment
                           and eligible_gifts.gift_date >= cast({{ dbt.dateadd('day', -recurring_active_days, 'assigned.result_date') }} as date)))
                 then 1 else 0 end)                                                as outcome,
        coalesce(sum(case when eligible_gifts.gift_date > assigned.assigned_date
                           and eligible_gifts.gift_date <= assigned.result_date
                          then eligible_gifts.amount end), 0)                     as revenue_uncapped,
        max(case when eligible_gifts.is_qualifying
                  and eligible_gifts.gift_date > cast({{ dbt.dateadd('day', -365, 'assigned.assigned_date') }} as date)
                  and eligible_gifts.gift_date <= assigned.assigned_date
                 then 1 else 0 end)                                                as gave_before
    from assigned
    left join eligible_gifts
        on eligible_gifts.person_id = assigned.person_id
    group by assigned.experiment_id, assigned.person_id

)

select
    assigned.experiment_id,
    assigned.person_id,
    assigned.arm,
    assigned.assigned_date,
    assigned.measure,
    assigned.window_days,
    assigned.result_date,
    outcomes.outcome,
    -- floored at 0 and capped at revenue_cap, so one big gift can't decide a test
    {{ pocore_helpers__clamp('outcomes.revenue_uncapped', 0, revenue_cap) }}                  as revenue,
    outcomes.revenue_uncapped,
    outcomes.gave_before,
    (assigned.result_date <= {{ as_of }})                                                     as is_complete
from assigned
inner join outcomes
    on  outcomes.experiment_id = assigned.experiment_id
    and outcomes.person_id     = assigned.person_id
