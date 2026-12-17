{#
  A moment per month-end: sum across people at one month-end, never across month-ends.
  Looking-back columns use only gifts on or before month_end_date. Looking-ahead columns (*_<N>d, is_complete_*,
  next_gave_date, days_to_next_gift, days_observed) are outcomes: never use them as model features.
#}

{%- set windows = pocore_engine_config__kpi_windows() -%}
{%- set retained_windows = pocore_engine_config__kpi_windows('retained') -%}
{%- set long_windows = pocore_engine_config__long_windows() -%}
{%- set bands = pocore_engine_config__bands() -%}
{%- set planning_window = pocore_client_config__module('insights').window_days | int -%}
{%- set touch_channels = pocore_client_config__module('touches').channels if var('touches_model', none) is not none else [] -%}

with

pocore_rollup__person__month_end_lookback as (select * from {{ ref('pocore_rollup__person__month_end_lookback') }}),

pocore_rollup__person__month_end_lookahead as (select * from {{ ref('pocore_rollup__person__month_end_lookahead') }}),

pocore__entity__person as (select * from {{ ref('pocore__entity__person') }}),

{%- if var('touches_model', none) is not none %}

pocore_rollup__person__month_end_touch as (select * from {{ ref('pocore_rollup__person__month_end_touch') }}),

{%- endif %}

-- a person's month-ends are consecutive, so lag() is the previous month-end
stage_changes as (

    select
        person_id,
        month_end_date,
        lag(lifecycle_stage) over (partition by person_id order by month_end_date)      as previous_lifecycle_stage,
        lifecycle_stage
    from pocore_rollup__person__month_end_lookback

),

stage_runs as (

    select
        stage_changes.*,
        sum(case when previous_lifecycle_stage is null or previous_lifecycle_stage <> lifecycle_stage then 1 else 0 end)
            over (partition by person_id order by month_end_date rows between unbounded preceding and current row) as stage_run_number
    from stage_changes

),

stage_tenure as (

    select
        stage_runs.person_id,
        stage_runs.month_end_date,
        stage_runs.previous_lifecycle_stage,
        min(stage_runs.month_end_date) over (partition by stage_runs.person_id, stage_runs.stage_run_number) as stage_entered_month_end,
        min(stage_runs.month_end_date) over ()                                                             as first_month_end_date
    from stage_runs

),

stage_tenure_columns as (

    select
        stage_tenure.person_id,
        stage_tenure.month_end_date,
        stage_tenure.previous_lifecycle_stage,
        stage_tenure.stage_entered_month_end,
        {{ dbt.datediff('stage_tenure.stage_entered_month_end', 'stage_tenure.month_end_date', 'month') }} as months_since_stage_entered,
        -- run starts at the first month-end in the data and the person existed before it (or has no created date)
        stage_tenure.stage_entered_month_end = stage_tenure.first_month_end_date
            and not coalesce(pocore__entity__person.created_at >= cast({{ dbt.date_trunc('month', 'stage_tenure.first_month_end_date') }} as date), false)
                                                                                                as is_stage_entered_before_data
    from stage_tenure
    inner join pocore__entity__person
        on pocore__entity__person.person_id = stage_tenure.person_id

),

{{ pocore_sql__planning_periods('pocore_rollup__person__month_end_lookback', [planning_window]) }}

select
    pocore_rollup__person__month_end_lookback.person_id,
    pocore_rollup__person__month_end_lookback.month_end_date,

    -- looking back
    {%- for c in pocore_columns__person_month_end() %}
    pocore_rollup__person__month_end_lookback.{{ c }},
    {%- endfor %}

    stage_tenure_columns.previous_lifecycle_stage,
    stage_tenure_columns.stage_entered_month_end,
    stage_tenure_columns.months_since_stage_entered,
    {{ pocore_helpers__band_case('stage_tenure_columns.months_since_stage_entered', bands.stage_tenure_band.bands, bands.stage_tenure_band.missing) }} as stage_tenure_band,
    stage_tenure_columns.is_stage_entered_before_data,

    {%- for stage in pocore_engine_config__lifecycle_stages() %}
    pocore__entity__person.is_standard_segment_population
        and pocore_rollup__person__month_end_lookback.lifecycle_stage = '{{ stage.id }}'          as is_std_{{ stage.id }},
    {%- endfor %}

    -- touch columns are null before a channel's coverage start, not 0
    {%- for channel in touch_channels %}
    pocore_rollup__person__month_end_touch.{{ channel }}_count_3m,
    pocore_rollup__person__month_end_touch.{{ channel }}_count_12m,
    pocore_rollup__person__month_end_touch.days_since_last_{{ channel }},
    {%- endfor %}

    -- the month-ends test planning pools for the report window (module__insights.window_days)
    planning_periods.is_planning_now,
    planning_periods.is_planning_recent,
    planning_periods.is_planning_same_season,

    -- looking ahead
    pocore_rollup__person__month_end_lookahead.next_gave_date,
    pocore_rollup__person__month_end_lookahead.days_to_next_gift,
    pocore_rollup__person__month_end_lookahead.days_observed,
    {%- for w in windows %}
    pocore_rollup__person__month_end_lookahead.gave_{{ w }}d,
    pocore_rollup__person__month_end_lookahead.started_monthly_{{ w }}d,
    pocore_rollup__person__month_end_lookahead.revenue_{{ w }}d,
    pocore_rollup__person__month_end_lookahead.revenue_uncapped_{{ w }}d,
    {%- if w in retained_windows %}
    pocore_rollup__person__month_end_lookahead.retained_{{ w }}d,
    {%- endif %}
    pocore_rollup__person__month_end_lookahead.is_complete_{{ w }}d{{ ',' if not loop.last }}
    {%- endfor %}
    {%- for w in long_windows %},
    pocore_rollup__person__month_end_lookahead.gave_{{ w }}d,
    pocore_rollup__person__month_end_lookahead.revenue_uncapped_{{ w }}d,
    pocore_rollup__person__month_end_lookahead.is_complete_{{ w }}d
    {%- endfor %}
from pocore_rollup__person__month_end_lookback
inner join pocore_rollup__person__month_end_lookahead
    on  pocore_rollup__person__month_end_lookahead.person_id   = pocore_rollup__person__month_end_lookback.person_id
    and pocore_rollup__person__month_end_lookahead.month_end_date = pocore_rollup__person__month_end_lookback.month_end_date
inner join stage_tenure_columns
    on  stage_tenure_columns.person_id     = pocore_rollup__person__month_end_lookback.person_id
    and stage_tenure_columns.month_end_date = pocore_rollup__person__month_end_lookback.month_end_date
inner join pocore__entity__person
    on pocore__entity__person.person_id = pocore_rollup__person__month_end_lookback.person_id
inner join planning_periods
    on  planning_periods.month_end_date = pocore_rollup__person__month_end_lookback.month_end_date
    and planning_periods.window_days    = {{ planning_window }}
{%- if var('touches_model', none) is not none %}
left join pocore_rollup__person__month_end_touch
    on  pocore_rollup__person__month_end_touch.person_id      = pocore_rollup__person__month_end_lookback.person_id
    and pocore_rollup__person__month_end_touch.month_end_date = pocore_rollup__person__month_end_lookback.month_end_date
{%- endif %}
