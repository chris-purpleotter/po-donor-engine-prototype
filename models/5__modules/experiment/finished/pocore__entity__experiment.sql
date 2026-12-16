{{ config(enabled=pocore_client_config__module_enabled('experiment')) }}

{#
  One row per configured test (module__experiment.tests), even before anyone is assigned: did the test side do
  something different from control? Readout numbers are null until is_finished (last person's window ended by
  as_of and both sides have people); the fairness checks are filled as soon as both sides have people.
  Range = difference -/+ z * pooled two-proportion standard error, z from module__experiment.alpha (two-sided).
  'lift' = range entirely above 0, 'drop' = entirely below 0.
#}

{%- set tests = pocore_client_config__experiment_tests() -%}
{%- set settings = pocore_client_config__module('experiment') -%}
{%- set alpha = pocore_client_config__module('experiment').alpha | float -%}
{%- set z = pocore_helpers__z(1 - alpha / 2) -%}
{%- set float = dbt.type_float() -%}
{%- set as_of = pocore_client_config__as_of_date() -%}

with

pocore__cohort__person_experiment as (select * from {{ ref('pocore__cohort__person_experiment') }}),

-- No tests configured: an empty table with the same columns.
tests as (
    {%- if tests | length == 0 %}
    select cast(null as {{ dbt.type_string() }}) as experiment_id, cast(null as {{ dbt.type_string() }}) as experiment_label,
           cast(null as {{ dbt.type_string() }}) as segment_id, cast(null as {{ dbt.type_string() }}) as measure,
           cast(null as {{ dbt.type_int() }}) as window_days, cast(null as {{ float }}) as intended_control_pct
    where 1 = 0
    {%- else %}
    {%- for t in tests %}
    select {{ pocore_helpers__string_literal(t.id) }}                         as experiment_id,
           {{ pocore_helpers__string_literal(t.label) }}                      as experiment_label,
           {% if t.segment_id %}{{ pocore_helpers__string_literal(t.segment_id) }}{% else %}cast(null as {{ dbt.type_string() }}){% endif %} as segment_id,
           {{ pocore_helpers__string_literal(t.measure) }}                    as measure,
           cast({{ t.window_days }} as {{ dbt.type_int() }})                  as window_days,
           cast({{ t.control_pct }} as {{ float }})                         as intended_control_pct
    {%- if not loop.last %} union all{% endif %}
    {%- endfor %}
    {%- endif %}
),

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
    from pocore__cohort__person_experiment
    group by experiment_id

),

joined as (

    select
        tests.experiment_id,
        tests.experiment_label,
        tests.segment_id,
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

-- *_raw = before the is_finished gate in the final select.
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

-- z * sqrt(p (1 - p) (1/n_test + 1/n_control)), p pooled across both sides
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
    segment_id,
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
    -- repeats the two checks above (can't reference a column alias in the same select)
    case when test_people > 0 and control_people > 0 then
        abs(cast(control_people as {{ float }}) / (test_people + control_people)
            - intended_control_pct / 100) <= {{ settings.split_tolerance }}
        and abs(test_gave_before_rate - control_gave_before_rate) <= gave_before_margin + 1e-9 end as is_trustworthy
from margins
