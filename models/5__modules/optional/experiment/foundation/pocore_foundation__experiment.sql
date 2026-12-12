{{ config(enabled=pocore_client_config__module_enabled('experiment')) }}

{#
  pocore_foundation__experiment — ONE ROW PER TEST (v0.18.0): did the test side do something different from
  the control side?
  Every test in module__experiment.tests gets a row, even before anyone is assigned to it.

    experiment_id, experiment_label, group_id, measure, window_days, intended_control_pct   from config
    test_people, control_people     people on each side
    control_share                        control_people / all people on the test
    first_assigned_date, last_assigned_date
    result_date                            last_assigned_date + window_days: results are final from this day
    is_finished                            result_date <= as_of, and both sides have people
  Finished numbers only (null until is_finished):
    test_rate, control_rate         share of each side whose outcome is 1 (pocore_foundation__person__experiment)
    rate_difference                        test_rate - control_rate
    difference_low, difference_high        rate_difference -/+ z * se, where z is the group module's
                                           z for alpha (two-sided) and se the two-proportion standard error
                                           with the two sides pooled: sqrt(p (1 - p) (1/n_test + 1/n_control)),
                                           p = both sides' outcomes / both sides' people
    result                                 'lift' (difference_low > 0), 'drop' (difference_high < 0),
                                           'no_difference', or 'not_finished'
    test_revenue_per_person, control_revenue_per_person   capped (revenue_cap), in the window
    extra_revenue                          (test - control revenue per person) * test_people
  Checks (were the two sides drawn fairly?), available as soon as people are assigned:
    test_gave_before_rate, control_gave_before_rate   share who gave in the 365 days before the list
    is_split_as_intended                   |control_share - intended_control_pct / 100| <= split_tolerance
    is_balanced                            the gave-before difference is within z * se (same formula)
    is_trustworthy                         is_split_as_intended and is_balanced (null until both sides
                                           have people)

  The pooled standard error, in words: if the test made no difference, both sides share one true
  rate p, best estimated from everyone together. The spread of (test rate - control rate) is then
  sqrt(p (1 - p) (1/n_test + 1/n_control)); z of those either side of the difference is the range.
  A range entirely above 0 is a lift, entirely below 0 a drop. The same formula, on gave_before,
  checks that the two sides were alike before the test.

  Input: pocore_foundation__person__experiment (one row per test x person). Settings: module__experiment.tests
  (via pocore_client_config__experiment_tests), module__experiment.split_tolerance, and the group
  module's alpha.
#}

{%- set tests = pocore_client_config__experiment_tests() -%}
{%- set settings = pocore_client_config__module('experiment') -%}
{%- set alpha = pocore_client_config__module('group').alpha | float -%}
{%- set z = pocore_helpers__z(1 - alpha / 2) -%}
{%- set float = dbt.type_float() -%}
{%- set as_of = pocore_client_config__as_of_date() -%}

with

pocore_foundation__person__experiment as (select * from {{ ref('pocore_foundation__person__experiment') }}),

-- One row per configured test (so a test shows up before anyone is assigned). With no tests
-- configured: an empty table with the same columns.
tests as (
    {%- if tests | length == 0 %}
    select cast(null as {{ dbt.type_string() }}) as experiment_id, cast(null as {{ dbt.type_string() }}) as experiment_label,
           cast(null as {{ dbt.type_string() }}) as group_id, cast(null as {{ dbt.type_string() }}) as measure,
           cast(null as {{ dbt.type_int() }}) as window_days, cast(null as {{ float }}) as intended_control_pct
    where 1 = 0
    {%- else %}
    {%- for t in tests %}
    select {{ pocore_helpers__string_literal(t.id) }}                         as experiment_id,
           {{ pocore_helpers__string_literal(t.label) }}                      as experiment_label,
           {% if t.group_id %}{{ pocore_helpers__string_literal(t.group_id) }}{% else %}cast(null as {{ dbt.type_string() }}){% endif %} as group_id,
           {{ pocore_helpers__string_literal(t.measure) }}                    as measure,
           cast({{ t.window_days }} as {{ dbt.type_int() }})                  as window_days,
           cast({{ t.control_pct }} as {{ float }})                         as intended_control_pct
    {%- if not loop.last %} union all{% endif %}
    {%- endfor %}
    {%- endif %}
),

-- Per test: people, outcomes, capped revenue and gave-before counts on each side, and dates.
sides as (

    select
        experiment_id,
        sum(case when arm = 'test' then 1 else 0 end)                          as test_people,
        sum(case when arm = 'control' then 1 else 0 end)                          as control_people,
        sum(case when arm = 'test' then outcome else 0 end)                    as test_outcomes,
        sum(case when arm = 'control' then outcome else 0 end)                    as control_outcomes,
        sum(case when arm = 'test' then revenue else 0 end)                    as test_revenue,
        sum(case when arm = 'control' then revenue else 0 end)                    as control_revenue,
        sum(case when arm = 'test' then gave_before else 0 end)                as test_gave_before,
        sum(case when arm = 'control' then gave_before else 0 end)                as control_gave_before,
        min(assigned_date)                                                          as first_assigned_date,
        max(assigned_date)                                                          as last_assigned_date,
        max(result_date)                                                            as result_date
    from pocore_foundation__person__experiment
    group by experiment_id

),

-- Every configured test with its side totals (counts 0 when nobody is assigned yet).
-- Finished = the last person's window has passed, and both sides have people.
joined as (

    select
        tests.experiment_id,
        tests.experiment_label,
        tests.group_id,
        tests.measure,
        tests.window_days,
        tests.intended_control_pct,
        coalesce(sides.test_people, 0)                                         as test_people,
        coalesce(sides.control_people, 0)                                         as control_people,
        sides.test_outcomes,
        sides.control_outcomes,
        sides.test_revenue,
        sides.control_revenue,
        sides.test_gave_before,
        sides.control_gave_before,
        sides.first_assigned_date,
        sides.last_assigned_date,
        sides.result_date,
        coalesce(sides.result_date <= {{ as_of }}
                 and sides.test_people > 0 and sides.control_people > 0, false) as is_finished
    from tests
    left join sides
        on sides.experiment_id = tests.experiment_id

),

-- Rates per side, the pooled rate (both sides together), and 1/n_test + 1/n_control.
-- All null unless both sides have people. *_raw = before the is_finished gate in the final select.
rates as (

    select
        joined.*,
        case when test_people > 0 and control_people > 0 then
            cast(test_outcomes as {{ float }}) / test_people end           as test_rate_raw,
        case when test_people > 0 and control_people > 0 then
            cast(control_outcomes as {{ float }}) / control_people end           as control_rate_raw,
        case when test_people > 0 and control_people > 0 then
            cast(test_outcomes + control_outcomes as {{ float }}) / (test_people + control_people) end as pooled_rate,
        case when test_people > 0 and control_people > 0 then
            cast(test_gave_before as {{ float }}) / test_people end        as test_gave_before_rate,
        case when test_people > 0 and control_people > 0 then
            cast(control_gave_before as {{ float }}) / control_people end        as control_gave_before_rate,
        case when test_people > 0 and control_people > 0 then
            cast(test_gave_before + control_gave_before as {{ float }}) / (test_people + control_people) end as pooled_gave_before_rate,
        case when test_people > 0 and control_people > 0 then
            1.0 / test_people + 1.0 / control_people end                      as inverse_sizes
    from joined

),

-- Margin = z * pooled standard error, for the outcome and for the gave-before check.
margins as (

    select
        rates.*,
        {{ z }} * sqrt(pooled_rate * (1 - pooled_rate) * inverse_sizes)                     as rate_margin,
        {{ z }} * sqrt(pooled_gave_before_rate * (1 - pooled_gave_before_rate) * inverse_sizes) as gave_before_margin
    from rates

)

select
    experiment_id,
    experiment_label,
    group_id,
    measure,
    window_days,
    intended_control_pct,
    test_people,
    control_people,
    case when test_people + control_people > 0 then
        cast(control_people as {{ float }}) / (test_people + control_people) end   as control_share,
    first_assigned_date,
    last_assigned_date,
    result_date,
    is_finished,
    case when is_finished then test_rate_raw end                                        as test_rate,
    case when is_finished then control_rate_raw end                                        as control_rate,
    case when is_finished then test_rate_raw - control_rate_raw end                   as rate_difference,
    -- the range: rate_difference -/+ rate_margin
    case when is_finished then test_rate_raw - control_rate_raw - rate_margin end     as difference_low,
    case when is_finished then test_rate_raw - control_rate_raw + rate_margin end     as difference_high,
    case
        when not is_finished                                                then 'not_finished'
        when test_rate_raw - control_rate_raw - rate_margin > 0      then 'lift'
        when test_rate_raw - control_rate_raw + rate_margin < 0      then 'drop'
        else 'no_difference'
    end                                                                                      as result,
    case when is_finished then cast(test_revenue as {{ float }}) / test_people end as test_revenue_per_person,
    case when is_finished then cast(control_revenue as {{ float }}) / control_people end as control_revenue_per_person,
    -- the per-person revenue difference, scaled up to everyone on the test side
    case when is_finished then
        (cast(test_revenue as {{ float }}) / test_people
         - cast(control_revenue as {{ float }}) / control_people) * test_people end as extra_revenue,
    test_gave_before_rate,
    control_gave_before_rate,
    case when test_people + control_people > 0 then
        abs(cast(control_people as {{ float }}) / (test_people + control_people)
            - intended_control_pct / 100) <= {{ settings.split_tolerance }} end            as is_split_as_intended,
    -- 1e-9: a float tolerance, so equal rates with a zero margin still count as balanced
    case when gave_before_margin is not null then
        abs(test_gave_before_rate - control_gave_before_rate) <= gave_before_margin + 1e-9 end as is_balanced,
    -- the two checks above repeated (a column can't be referenced in the same select)
    case when test_people > 0 and control_people > 0 then
        abs(cast(control_people as {{ float }}) / (test_people + control_people)
            - intended_control_pct / 100) <= {{ settings.split_tolerance }}
        and abs(test_gave_before_rate - control_gave_before_rate) <= gave_before_margin + 1e-9 end as is_trustworthy
from margins
