{#
  The month-ends test planning pools, per month-end x outcome window (days). A month-end is finished for a window
  when the whole window lies on or before the as-of date. Most recent first:
    is_planning_now           the latest month-end
    is_planning_recent        the last baseline_recent_anchors finished month-ends
    is_planning_typical       the last baseline_typical_months finished month-ends
    is_planning_same_season   finished month-ends 11-13 months before the latest
  Emits CTEs for the caller's `with` list, ending in planning_periods (month_end_date, window_days, the four flags).
  month_ends: a relation or CTE name with month_end_date. Used by pocore_sql__segment_planning and the month-end
  snapshot, so both pool the same month-ends.
#}
{% macro pocore_sql__planning_periods(month_ends, windows) %}
{%- set insights = po_core.pocore_client_config__module('insights') -%}
planning_dates as (select distinct month_end_date from {{ month_ends }}),

planning_latest as (select max(month_end_date) as month_end_date from planning_dates),

planning_windows as (
    {%- for w in windows | unique | list %}
    select
        planning_dates.month_end_date,
        {{ w }}                                                                 as window_days,
        cast({{ dbt.dateadd('day', w, 'planning_dates.month_end_date') }} as date)
            <= {{ po_core.pocore_client_config__as_of_date() }}                 as is_finished
    from planning_dates
    {%- if not loop.last %}
    union all
    {%- endif %}
    {%- endfor %}
),

planning_ranked as (

    select
        planning_windows.*,
        planning_windows.month_end_date = planning_latest.month_end_date        as is_planning_now,
        (extract(year from planning_latest.month_end_date) * 12 + extract(month from planning_latest.month_end_date))
            - (extract(year from planning_windows.month_end_date) * 12 + extract(month from planning_windows.month_end_date))
                                                                                as months_back,
        case when planning_windows.is_finished
             then row_number() over (partition by planning_windows.window_days, planning_windows.is_finished
                                     order by planning_windows.month_end_date desc)
        end                                                                     as finished_rank
    from planning_windows
    cross join planning_latest

),

planning_periods as (

    select
        month_end_date,
        window_days,
        is_planning_now,
        coalesce(finished_rank <= {{ insights.baseline_recent_anchors | int }}, false)   as is_planning_recent,
        coalesce(finished_rank <= {{ insights.baseline_typical_months | int }}, false)   as is_planning_typical,
        is_finished and months_back between 11 and 13                                    as is_planning_same_season
    from planning_ranked

)
{% endmacro %}
