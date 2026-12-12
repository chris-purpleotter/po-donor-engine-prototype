{#
  pocore__group__month — ONE ROW PER GROUP x MONTH-END (whole groups only).
  A plain time series: how big each group was, how many people moved in and out that
  month, and how its people behaved afterwards (every KPI window as columns):
  gave_rate_<N>d (gave a qualifying gift), retained_rate_<N>d (still an active sustainer
  N days later: the one that matters for sustainers; 90+ days only), revenue_per_person_<N>d
  (average revenue per person in the window, each person capped at revenue_cap: for planning
  maths) and revenue_per_person_uncapped_<N>d (actual dollars: for "how much did they give").
  Use is_complete_<N>d to drop months whose window hasn't finished yet.

  THE GROUP'S OWN MEASURE (v0.3.7), so simple queries need no CASE over measure columns:
    primary_kpi, primary_window_days   the group's measure and headline window (as pocore__group)
    primary_rate, primary_count,       that measure at that window: the headline number
    is_primary_complete
    primary_rate_<N>d, primary_count_<N>d   that measure at every window (null where the measure
                                       has no such window: retained at 30 days)
  e.g. trend:  select month_end_date, primary_rate from ... where group_id = 'x' and is_primary_complete
  people_in_group is a point-in-time count: don't add it across months.
  people_entering / people_leaving ARE monthly flows: adding them across months is fine.
  gave_count_<N>d / retained_count_<N>d are the numerators behind the rates, so a BI tool can
  pool rates correctly over any set of months: sum(gave_count_90d) / sum(people_in_group)
  (filter is_complete_90d first). Never average the rate columns.

  LONG RUN (v0.11.0): gave_count_730d / _1095d, gave_rate_*, revenue_per_person_uncapped_* and
  is_complete_*: of the people in the group at the month-end, how many gave within 2 and 3 years,
  and what they gave per person (actual dollars). From pocore_foundation__person__month_end's long-run
  columns; not test windows. e.g. the group at each fiscal year-end, followed for 1-3 years:
  gave_count_365d / _730d / _1095d over people_in_group, where is_fiscal_year_end.

  Inputs (all from this module or the foundation):
    pocore_group__baselines__month        the test-window rates and revenue means (long: one row
                                          per KPI x window), pivoted to columns in `outcomes`
    pocore_foundation__person__group__month_end   +   the long-run (730d / 1095d) outcomes, summed per group
    pocore_foundation__person__month_end  in `long_run` (not in the baselines: not test windows)
    pocore_group__flows__month            people_entering / people_leaving
    pocore_sql__primary_choices()         each group's primary KPI and window (shared with pocore__group)

  Jinja loop names below: w = a window in days, k = a KPI (measure) id.
#}

{%- set windows = pocore_engine_config__kpi_windows() -%}
{%- set retained_windows = pocore_engine_config__kpi_windows('retained') -%}
{%- set measure_ids = pocore_engine_config__measure_ids() -%}
{%- set long_windows = pocore_engine_config__long_windows() -%}

with

pocore_foundation__person__group__month_end as (select * from {{ ref('pocore_foundation__person__group__month_end') }}),

pocore_foundation__person__month_end as (select * from {{ ref('pocore_foundation__person__month_end') }}),

pocore_group__baselines__month as (select * from {{ ref('pocore_group__baselines__month') }}),

pocore_group__flows__month as (select * from {{ ref('pocore_group__flows__month') }}),

-- Pivot the long baselines (one row per group x month-end x KPI x window) to one row per
-- group x month-end with a column per KPI x window. Each max(case ...) picks the single
-- matching row; max() only exists to collapse the group by.
--   *_count = round(rate * n): baselines stores the share, so the count is rebuilt from it.
--   is_complete_<N>d is read off the 'gave' rows: completeness depends only on the month-end
--   and the window, so it is the same for every KPI at that window.
outcomes as (

    select
        group_id,
        group_label,
        group_source,
        anchor_date                                                                       as snapshot_date,
        max(n)                                                                            as people_in_group
        {%- for w in windows %},
        max(case when kpi_id = 'gave' and outcome_window_days = {{ w }} then value end)              as gave_rate_{{ w }}d,
        {%- if w in retained_windows %}
        max(case when kpi_id = 'retained' and outcome_window_days = {{ w }} then value end)          as retained_rate_{{ w }}d,
        cast(round(max(case when kpi_id = 'retained' and outcome_window_days = {{ w }} then value * n end)) as {{ dbt.type_int() }}) as retained_count_{{ w }}d,
        {%- endif %}
        cast(round(max(case when kpi_id = 'gave' and outcome_window_days = {{ w }} then value * n end)) as {{ dbt.type_int() }})     as gave_count_{{ w }}d,
        max(case when kpi_id = 'started_monthly' and outcome_window_days = {{ w }} then value end)   as started_monthly_rate_{{ w }}d,
        cast(round(max(case when kpi_id = 'started_monthly' and outcome_window_days = {{ w }} then value * n end)) as {{ dbt.type_int() }}) as started_monthly_count_{{ w }}d,
        max(case when kpi_id = 'revenue_per_donor' and outcome_window_days = {{ w }} then value end) as revenue_per_person_{{ w }}d,
        max(case when kpi_id = 'revenue_per_donor' and outcome_window_days = {{ w }} then value_uncapped end) as revenue_per_person_uncapped_{{ w }}d,
        max(case when kpi_id = 'gave' and outcome_window_days = {{ w }}
                 then case when is_window_complete then 1 else 0 end end) = 1               as is_complete_{{ w }}d
        {%- endfor %}
    from pocore_group__baselines__month
    group by group_id, group_label, group_source, anchor_date

),

-- Long-run outcomes (730 / 1095 days) of the group's people, summed per group x month-end.
-- Not test windows, so not in the baselines: computed straight from membership + foundation.
long_run as (

    select
        pocore_foundation__person__group__month_end.group_id,
        pocore_foundation__person__group__month_end.month_end_date                                            as snapshot_date
        {%- for w in long_windows %},
        sum(pocore_foundation__person__month_end.gave_{{ w }}d)                                    as gave_count_{{ w }}d,
        sum(pocore_foundation__person__month_end.revenue_uncapped_{{ w }}d)                        as revenue_uncapped_{{ w }}d,
        max(case when pocore_foundation__person__month_end.is_complete_{{ w }}d then 1 else 0 end) = 1 as is_complete_{{ w }}d
        {%- endfor %}
    from pocore_foundation__person__group__month_end
    inner join pocore_foundation__person__month_end
        on  pocore_foundation__person__month_end.person_id      = pocore_foundation__person__group__month_end.person_id
        and pocore_foundation__person__month_end.month_end_date = pocore_foundation__person__group__month_end.month_end_date
    group by pocore_foundation__person__group__month_end.group_id, pocore_foundation__person__group__month_end.month_end_date

),

primary_choices as (
    {{ pocore_sql__primary_choices() }}
),

-- The group's own measure at every window: for each window, pick the rate / count column of
-- the group's primary_kpi. A KPI without that window (retained at 30 days) has no WHEN, so null.
with_primary as (

    select
        outcomes.*,
        primary_choices.primary_kpi,
        primary_choices.primary_window_days
        {%- for w in windows %},
        case primary_choices.primary_kpi
            {%- for k in measure_ids if w in pocore_engine_config__kpi_windows(k) %}
            when '{{ k }}' then outcomes.{{ k }}_rate_{{ w }}d
            {%- endfor %}
        end                                                                           as primary_rate_{{ w }}d,
        case primary_choices.primary_kpi
            {%- for k in measure_ids if w in pocore_engine_config__kpi_windows(k) %}
            when '{{ k }}' then outcomes.{{ k }}_count_{{ w }}d
            {%- endfor %}
        end                                                                           as primary_count_{{ w }}d
        {%- endfor %}
    from outcomes
    left join primary_choices
        on primary_choices.group_id = outcomes.group_id

)

select
    with_primary.group_id,
    with_primary.group_label,
    with_primary.group_source,
    with_primary.snapshot_date                                                                   as month_end_date,
    with_primary.people_in_group,
    -- the last month-end of a fiscal year (the next day is in the next fiscal year): where to start
    -- "follow the group for 1-3 years" so each year after is a whole fiscal year
    ({{ pocore_helpers__fiscal_year('with_primary.snapshot_date') }}
        <> {{ pocore_helpers__fiscal_year("cast(" ~ dbt.dateadd('day', 1, 'with_primary.snapshot_date') ~ " as date)") }}) as is_fiscal_year_end,
    pocore_group__flows__month.donors_entering                                                                 as people_entering,
    pocore_group__flows__month.donors_leaving                                                                  as people_leaving,
    -- the headline: the primary measure at the group's primary window
    with_primary.primary_kpi,
    with_primary.primary_window_days,
    case with_primary.primary_window_days
        {%- for w in windows %}
        when {{ w }} then with_primary.primary_rate_{{ w }}d
        {%- endfor %}
    end                                                                               as primary_rate,
    case with_primary.primary_window_days
        {%- for w in windows %}
        when {{ w }} then with_primary.primary_count_{{ w }}d
        {%- endfor %}
    end                                                                               as primary_count,
    case with_primary.primary_window_days
        {%- for w in windows %}
        when {{ w }} then with_primary.is_complete_{{ w }}d
        {%- endfor %}
    end                                                                               as is_primary_complete
    {%- for w in windows %},
    with_primary.primary_rate_{{ w }}d,
    with_primary.primary_count_{{ w }}d
    {%- endfor %}
    {%- for w in windows %},
    with_primary.gave_rate_{{ w }}d,
    {%- if w in retained_windows %}
    with_primary.retained_rate_{{ w }}d,
    with_primary.retained_count_{{ w }}d,
    {%- endif %}
    with_primary.gave_count_{{ w }}d,
    with_primary.started_monthly_rate_{{ w }}d,
    with_primary.started_monthly_count_{{ w }}d,
    with_primary.revenue_per_person_{{ w }}d,
    with_primary.revenue_per_person_uncapped_{{ w }}d,
    with_primary.is_complete_{{ w }}d
    {%- endfor %}
    {%- for w in long_windows %},
    cast(long_run.gave_count_{{ w }}d as {{ dbt.type_int() }})                                    as gave_count_{{ w }}d,
    case when with_primary.people_in_group > 0
         then cast(long_run.gave_count_{{ w }}d as {{ dbt.type_float() }}) / with_primary.people_in_group end as gave_rate_{{ w }}d,
    case when with_primary.people_in_group > 0
         then cast(long_run.revenue_uncapped_{{ w }}d as {{ dbt.type_float() }}) / with_primary.people_in_group end as revenue_per_person_uncapped_{{ w }}d,
    long_run.is_complete_{{ w }}d
    {%- endfor %}
from with_primary
left join pocore_group__flows__month
    on  pocore_group__flows__month.group_id    = with_primary.group_id
    and pocore_group__flows__month.snapshot_date = with_primary.snapshot_date
left join long_run
    on  long_run.group_id      = with_primary.group_id
    and long_run.snapshot_date = with_primary.snapshot_date
