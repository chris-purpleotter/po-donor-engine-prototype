{#
  pocore__snapshot__person_month_end — ONE ROW PER PERSON x MONTH-END (the last
  `snapshot_lookback_months` month-ends up to as_of, from the month the person existed).
  The SNAPSHOT FACT of the engine's star: a MOMENT, so never sum across month-ends.

  Each row looks both ways from its month-end ("as of, no peeking"):
    BACKWARD (features): what was true about the person on that date, using only gifts on
      or before it. The ingredients sit next to the derived values (days_since_last_gift,
      gift_count_12m ... next to lifecycle_stage).
    FORWARD (outcomes): what the person did in the N days AFTER that date: gave_<N>d,
      started_monthly_<N>d (signed up to a new monthly plan),
      revenue_<N>d (capped), revenue_uncapped_<N>d, retained_<N>d, and is_complete_<N>d
      (false while the window hasn't fully happened yet: never treat those as final), and
      next_gave_date / days_to_next_gift (the first qualifying gift in the 1095 days after; null if none) with
      days_observed (how long we have watched, at most 1095 days), so a null reads "not in days_observed days".
    LONG-RUN (v0.11.0): gave_730d / gave_1095d, revenue_uncapped_730d / _1095d and is_complete_730d /
      _1095d: did they give, and how much, within 2 and 3 years. Same definitions as the 365-day
      columns; not test windows (no baselines or power are built for them).

  This is the table every engine baseline is built from, and a training set for prediction models
  IF features and targets are kept apart: features are the looking-back columns; targets are the
  looking-ahead ones (every *_<N>d column, is_complete_*, next_gave_date, days_to_next_gift,
  days_observed). Using a looking-ahead column as a feature leaks the answer.

  Not summable across month-ends: lifetime, 12-month, year-to-date and prior-year values are
  running totals as of each month-end, and outcome windows overlap. Sum across PEOPLE at one
  month-end only. For giving per period use pocore__event__gift.
  Who the person is (region, channel): join pocore__entity__person on person_id.

  STAGE TENURE (how long in the current lifecycle stage), from the person's own month-ends:
    previous_lifecycle_stage      the stage at the previous month-end (null at the person's first month-end)
    stage_entered_month_end       the first month-end of the current unbroken run in this stage
    months_since_stage_entered    0 = entered this month-end, 1 = a month ago ...
    stage_tenure_band             months_since_stage_entered in bands (pocore_engine_config__bands)
    is_stage_entered_before_data  the run starts at the first month-end the engine looks at and the person existed
                                  before it: the real start is earlier and unknown (leave these out of "how long")
  CONTACT PRESSURE (optional, touches_model + module__touches.channels): per listed channel <channel>_count_3m,
  <channel>_count_12m, days_since_last_<channel> (pocore_rollup__person__month_end_touch). Null before the
  channel's coverage start, never 0.
  STANDARD SEGMENTS (SPEC §6.7): is_std_<stage> is true when the person is in the standard segment population
  (pocore__entity__person.is_standard_segment_population: individuals who aren't deceased) and in that lifecycle
  stage at the month-end. Organisations keep their stage but are in no standard segment (the segments are individual-donor
  playbooks); a client's own segments can include them. The report's segment_std_* saved queries point at them; a client's own segments are columns in their
  client_segments model.

  So MetricFlow can count who entered a stage at a month-end (lifecycle_stage = 'lapsed' and months_since_stage_entered = 0;
  not previous_lifecycle_stage <> 'lapsed', which misses people at their first month-end, where previous is null),
  where they came from (previous_lifecycle_stage), and how long people have been in it, at any month-end, any filter.

  Built by joining the two rollups 1:1 on (person_id, month-end): the lookahead has exactly one
  row per lookback row (its month_ends are the lookback's snapshot dates), so the inner join drops
  nothing. Column lists: macro pocore_columns__person_month_end (looking back) and the KPI /
  long-run windows (looking ahead). Both rollups call the date month_end_date (0.24.0).
#}

{%- set windows = pocore_engine_config__kpi_windows() -%}
{%- set retained_windows = pocore_engine_config__kpi_windows('retained') -%}
{%- set long_windows = pocore_engine_config__long_windows() -%}
{%- set bands = pocore_engine_config__bands() -%}
{%- set touch_channels = pocore_client_config__module('touches').channels if var('touches_model', none) is not none else [] -%}

with

pocore_rollup__person__month_end_lookback as (select * from {{ ref('pocore_rollup__person__month_end_lookback') }}),

pocore_rollup__person__month_end_lookahead as (select * from {{ ref('pocore_rollup__person__month_end_lookahead') }}),

pocore__entity__person as (select * from {{ ref('pocore__entity__person') }}),

{%- if var('touches_model', none) is not none %}

pocore_rollup__person__month_end_touch as (select * from {{ ref('pocore_rollup__person__month_end_touch') }}),

{%- endif %}

-- Each month-end with the stage at the person's previous month-end (month-ends are consecutive per person).
stage_changes as (

    select
        person_id,
        month_end_date,
        lag(lifecycle_stage) over (partition by person_id order by month_end_date)      as previous_lifecycle_stage,
        lifecycle_stage
    from pocore_rollup__person__month_end_lookback

),

-- Number the person's unbroken runs in one stage: a new run starts whenever the stage changes.
stage_runs as (

    select
        stage_changes.*,
        sum(case when previous_lifecycle_stage is null or previous_lifecycle_stage <> lifecycle_stage then 1 else 0 end)
            over (partition by person_id order by month_end_date rows between unbounded preceding and current row) as stage_run_number
    from stage_changes

),

-- The run's first month-end, and the first month-end the engine looks at.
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
        -- unknown start: the run begins at the first month-end we look at, and the person may have existed before
        -- that month (created before it, or no created date)
        stage_tenure.stage_entered_month_end = stage_tenure.first_month_end_date
            and not coalesce(pocore__entity__person.created_at >= cast({{ dbt.date_trunc('month', 'stage_tenure.first_month_end_date') }} as date), false)
                                                                                                as is_stage_entered_before_data
    from stage_tenure
    inner join pocore__entity__person
        on pocore__entity__person.person_id = stage_tenure.person_id

)

select
    pocore_rollup__person__month_end_lookback.person_id,
    pocore_rollup__person__month_end_lookback.month_end_date,

    -- state as of month_end_date (looking back): the column list in macros/columns/pocore_columns__person_month_end.sql
    {%- for c in pocore_columns__person_month_end() %}
    pocore_rollup__person__month_end_lookback.{{ c }},
    {%- endfor %}

    -- how long in the current lifecycle stage
    stage_tenure_columns.previous_lifecycle_stage,
    stage_tenure_columns.stage_entered_month_end,
    stage_tenure_columns.months_since_stage_entered,
    {{ pocore_helpers__band_case('stage_tenure_columns.months_since_stage_entered', bands.stage_tenure_band.bands, bands.stage_tenure_band.missing) }} as stage_tenure_band,
    stage_tenure_columns.is_stage_entered_before_data,

    -- the standard segments
    {#- one per stage in pocore_engine_config__lifecycle_stages(), so a new stage can't miss its segment #}
    {%- for stage in pocore_engine_config__lifecycle_stages() %}
    pocore__entity__person.is_standard_segment_population
        and pocore_rollup__person__month_end_lookback.lifecycle_stage = '{{ stage.id }}'          as is_std_{{ stage.id }},
    {%- endfor %}

    -- contact pressure as of month_end_date (module__touches.channels; null before a channel's coverage start)
    {%- for channel in touch_channels %}
    pocore_rollup__person__month_end_touch.{{ channel }}_count_3m,
    pocore_rollup__person__month_end_touch.{{ channel }}_count_12m,
    pocore_rollup__person__month_end_touch.days_since_last_{{ channel }},
    {%- endfor %}

    -- outcomes after month_end_date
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
{%- if var('touches_model', none) is not none %}
left join pocore_rollup__person__month_end_touch
    on  pocore_rollup__person__month_end_touch.person_id      = pocore_rollup__person__month_end_lookback.person_id
    and pocore_rollup__person__month_end_touch.month_end_date = pocore_rollup__person__month_end_lookback.month_end_date
{%- endif %}
