{{ config(enabled=pocore_client_config__module_enabled('experiment')) }}

{#
  pocore__experiment — ONE ROW PER TEST (v0.18.0): did contacting people change what they did?
  Every test in module__experiment.tests gets a row, even before anyone is assigned to it.

    experiment_id, experiment_label, group_id, measure, window_days, intended_held_back_pct   from config
    contacted_people, held_back_people     people on each side
    held_back_share                        held_back_people / all people on the test
    first_assigned_date, last_assigned_date
    result_date                            last_assigned_date + window_days: results are final from this day
    is_finished                            result_date <= as_of, and both sides have people
  Finished numbers only (null until is_finished):
    contacted_rate, held_back_rate         share of each side whose outcome is 1 (pocore_experiment__person)
    rate_difference                        contacted_rate - held_back_rate
    difference_low, difference_high        rate_difference -/+ z * se, where z is the group module's
                                           z for alpha (two-sided) and se the two-proportion standard error
                                           with the two sides pooled: sqrt(p (1 - p) (1/n_contacted + 1/n_held_back))
    result                                 'lift' (difference_low > 0), 'drop' (difference_high < 0),
                                           'no_difference', or 'not_finished'
    contacted_revenue_per_person, held_back_revenue_per_person   capped (revenue_cap), in the window
    extra_revenue                          (contacted - held_back revenue per person) * contacted_people
  Checks (were the two sides drawn fairly?), available as soon as people are assigned:
    contacted_gave_before_rate, held_back_gave_before_rate   share who gave in the 365 days before the list
    is_split_as_intended                   |held_back_share - intended_held_back_pct / 100| <= split_tolerance
    is_balanced                            the gave-before difference is within z * se (same formula)
    is_trustworthy                         is_split_as_intended and is_balanced
#}

{%- set tests = pocore_client_config__experiment_tests() -%}
{%- set settings = pocore_client_config__module('experiment') -%}
{%- set alpha = pocore_client_config__module('group').alpha | float -%}
{%- set z = pocore_helpers__z(1 - alpha / 2) -%}
{%- set float = dbt.type_float() -%}
{%- set as_of = pocore_client_config__as_of_date() -%}

with

pocore_experiment__person as (select * from {{ ref('pocore_experiment__person') }}),

tests as (
    {%- if tests | length == 0 %}
    select cast(null as {{ dbt.type_string() }}) as experiment_id, cast(null as {{ dbt.type_string() }}) as experiment_label,
           cast(null as {{ dbt.type_string() }}) as group_id, cast(null as {{ dbt.type_string() }}) as measure,
           cast(null as {{ dbt.type_int() }}) as window_days, cast(null as {{ float }}) as intended_held_back_pct
    where 1 = 0
    {%- else %}
    {%- for t in tests %}
    select {{ pocore_helpers__string_literal(t.id) }}                         as experiment_id,
           {{ pocore_helpers__string_literal(t.label) }}                      as experiment_label,
           {% if t.group_id %}{{ pocore_helpers__string_literal(t.group_id) }}{% else %}cast(null as {{ dbt.type_string() }}){% endif %} as group_id,
           {{ pocore_helpers__string_literal(t.measure) }}                    as measure,
           cast({{ t.window_days }} as {{ dbt.type_int() }})                  as window_days,
           cast({{ t.held_back_pct }} as {{ float }})                         as intended_held_back_pct
    {%- if not loop.last %} union all{% endif %}
    {%- endfor %}
    {%- endif %}
),

sides as (

    select
        experiment_id,
        sum(case when arm = 'contacted' then 1 else 0 end)                          as contacted_people,
        sum(case when arm = 'held_back' then 1 else 0 end)                          as held_back_people,
        sum(case when arm = 'contacted' then outcome else 0 end)                    as contacted_outcomes,
        sum(case when arm = 'held_back' then outcome else 0 end)                    as held_back_outcomes,
        sum(case when arm = 'contacted' then revenue else 0 end)                    as contacted_revenue,
        sum(case when arm = 'held_back' then revenue else 0 end)                    as held_back_revenue,
        sum(case when arm = 'contacted' then gave_before else 0 end)                as contacted_gave_before,
        sum(case when arm = 'held_back' then gave_before else 0 end)                as held_back_gave_before,
        min(assigned_date)                                                          as first_assigned_date,
        max(assigned_date)                                                          as last_assigned_date,
        max(result_date)                                                            as result_date
    from pocore_experiment__person
    group by experiment_id

),

joined as (

    select
        tests.experiment_id,
        tests.experiment_label,
        tests.group_id,
        tests.measure,
        tests.window_days,
        tests.intended_held_back_pct,
        coalesce(sides.contacted_people, 0)                                         as contacted_people,
        coalesce(sides.held_back_people, 0)                                         as held_back_people,
        sides.contacted_outcomes,
        sides.held_back_outcomes,
        sides.contacted_revenue,
        sides.held_back_revenue,
        sides.contacted_gave_before,
        sides.held_back_gave_before,
        sides.first_assigned_date,
        sides.last_assigned_date,
        sides.result_date,
        coalesce(sides.result_date <= {{ as_of }}
                 and sides.contacted_people > 0 and sides.held_back_people > 0, false) as is_finished
    from tests
    left join sides
        on sides.experiment_id = tests.experiment_id

),

rates as (

    select
        joined.*,
        case when contacted_people > 0 and held_back_people > 0 then
            cast(contacted_outcomes as {{ float }}) / contacted_people end           as contacted_rate_raw,
        case when contacted_people > 0 and held_back_people > 0 then
            cast(held_back_outcomes as {{ float }}) / held_back_people end           as held_back_rate_raw,
        case when contacted_people > 0 and held_back_people > 0 then
            cast(contacted_outcomes + held_back_outcomes as {{ float }}) / (contacted_people + held_back_people) end as pooled_rate,
        case when contacted_people > 0 and held_back_people > 0 then
            cast(contacted_gave_before as {{ float }}) / contacted_people end        as contacted_gave_before_rate,
        case when contacted_people > 0 and held_back_people > 0 then
            cast(held_back_gave_before as {{ float }}) / held_back_people end        as held_back_gave_before_rate,
        case when contacted_people > 0 and held_back_people > 0 then
            cast(contacted_gave_before + held_back_gave_before as {{ float }}) / (contacted_people + held_back_people) end as pooled_gave_before_rate,
        case when contacted_people > 0 and held_back_people > 0 then
            1.0 / contacted_people + 1.0 / held_back_people end                      as inverse_sizes
    from joined

),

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
    intended_held_back_pct,
    contacted_people,
    held_back_people,
    case when contacted_people + held_back_people > 0 then
        cast(held_back_people as {{ float }}) / (contacted_people + held_back_people) end   as held_back_share,
    first_assigned_date,
    last_assigned_date,
    result_date,
    is_finished,
    case when is_finished then contacted_rate_raw end                                        as contacted_rate,
    case when is_finished then held_back_rate_raw end                                        as held_back_rate,
    case when is_finished then contacted_rate_raw - held_back_rate_raw end                   as rate_difference,
    case when is_finished then contacted_rate_raw - held_back_rate_raw - rate_margin end     as difference_low,
    case when is_finished then contacted_rate_raw - held_back_rate_raw + rate_margin end     as difference_high,
    case
        when not is_finished                                                then 'not_finished'
        when contacted_rate_raw - held_back_rate_raw - rate_margin > 0      then 'lift'
        when contacted_rate_raw - held_back_rate_raw + rate_margin < 0      then 'drop'
        else 'no_difference'
    end                                                                                      as result,
    case when is_finished then cast(contacted_revenue as {{ float }}) / contacted_people end as contacted_revenue_per_person,
    case when is_finished then cast(held_back_revenue as {{ float }}) / held_back_people end as held_back_revenue_per_person,
    case when is_finished then
        (cast(contacted_revenue as {{ float }}) / contacted_people
         - cast(held_back_revenue as {{ float }}) / held_back_people) * contacted_people end as extra_revenue,
    contacted_gave_before_rate,
    held_back_gave_before_rate,
    case when contacted_people + held_back_people > 0 then
        abs(cast(held_back_people as {{ float }}) / (contacted_people + held_back_people)
            - intended_held_back_pct / 100) <= {{ settings.split_tolerance }} end            as is_split_as_intended,
    case when gave_before_margin is not null then
        abs(contacted_gave_before_rate - held_back_gave_before_rate) <= gave_before_margin + 1e-9 end as is_balanced,
    case when contacted_people > 0 and held_back_people > 0 then
        abs(cast(held_back_people as {{ float }}) / (contacted_people + held_back_people)
            - intended_held_back_pct / 100) <= {{ settings.split_tolerance }}
        and abs(contacted_gave_before_rate - held_back_gave_before_rate) <= gave_before_margin + 1e-9 end as is_trustworthy
from margins
