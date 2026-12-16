{#
  Test planning, one row per segment: the standard segments (is_std_* on the month-end table) and every is_cust_*
  column of the client's client_segments model. A column's YAML meta may set primary_kpi, primary_window_days and
  boxes; its description is the label.

  Per month-end, the segment's people, successes on its KPI within its window, and revenue. Then, over finished
  month-ends only, most recent first:
    rate_recent       the last baseline_recent_anchors month-ends, pooled (each weighted by its people)
    rate_typical      the last baseline_typical_months month-ends, pooled
    rate_same_season  the month-ends 11-13 months before the latest month-end, pooled
    planning rate     same season, else recent
    detectable_lift   test_z * sqrt(variance * (1/people_test + 1/people_holdout))
#}

{% macro pocore_sql__segment_list(client_segments) %}
    {%- set kpi_windows = {'gave': [30, 90, 180, 365], 'started_monthly': [30, 90, 180, 365],
                           'revenue_per_donor': [30, 90, 180, 365], 'retained': [90, 180, 365]} -%}
    {%- set default_window = po_core.pocore_client_config__module('insights').window_days | int -%}
    {%- set segments = [] -%}
    {%- for stage in po_core.pocore_engine_config__lifecycle_stages() -%}
        {%- do segments.append({'id': 'std_' ~ stage.id, 'kind': 'standard', 'label': stage.label,
                                'column': 'month_ends.is_std_' ~ stage.id, 'kpi': stage.primary_kpi,
                                'window': stage.primary_window_days, 'boxes': {'lifecycle_stage': [stage.id]}}) -%}
    {%- endfor -%}
    {%- if not execute -%}
        {{ return(segments) }}
    {%- endif -%}

    {%- set columns_meta = {} -%}
    {%- for node in graph.nodes.values() if node.resource_type == 'model' and node.name == client_segments.identifier -%}
        {%- for name, column in node.columns.items() -%}
            {%- do columns_meta.update({name | lower: {'meta': column.meta or {}, 'description': column.description}}) -%}
        {%- endfor -%}
    {%- endfor -%}

    {%- for column in adapter.get_columns_in_relation(client_segments) -%}
        {%- set name = column.name | lower -%}
        {%- if name in ['person_id', 'month_end_date'] -%}
        {%- elif not name.startswith('is_cust_') -%}
            {{ exceptions.raise_compiler_error("po_core: client_segments column '" ~ name ~ "': every segment column is named is_cust_<id> (and nothing else goes in client_segments)") }}
        {%- else -%}
            {%- set info = columns_meta.get(name, {'meta': {}, 'description': ''}) -%}
            {%- set meta = info.meta -%}
            {%- for key in meta -%}
                {%- if key not in ['primary_kpi', 'primary_window_days', 'boxes'] -%}
                    {{ exceptions.raise_compiler_error("po_core: client_segments." ~ name ~ " meta has '" ~ key ~ "'; settings: primary_kpi, primary_window_days, boxes") }}
                {%- endif -%}
            {%- endfor -%}
            {%- set kpi = meta.get('primary_kpi', 'gave') -%}
            {%- set window = meta.get('primary_window_days', default_window) | int -%}
            {%- if kpi not in kpi_windows -%}
                {{ exceptions.raise_compiler_error("po_core: client_segments." ~ name ~ " primary_kpi '" ~ kpi ~ "' must be one of " ~ kpi_windows.keys() | join(', ')) }}
            {%- endif -%}
            {%- if window not in kpi_windows[kpi] -%}
                {{ exceptions.raise_compiler_error("po_core: client_segments." ~ name ~ " primary_window_days " ~ window ~ " must be one of " ~ kpi_windows[kpi] | join(', ') ~ " for " ~ kpi) }}
            {%- endif -%}
            {%- set id = name[3:] -%}
            {%- do segments.append({'id': id, 'kind': 'custom', 'label': info.description or id,
                                    'column': 'client_segments.' ~ name, 'kpi': kpi, 'window': window,
                                    'boxes': meta.get('boxes') or {}}) -%}
        {%- endif -%}
    {%- endfor -%}
    {{ return(segments) }}
{% endmacro %}


{% macro pocore_sql__box_value(value) -%}
    {%- if value is sameas true or value is sameas false -%}{{ value | lower }}
    {%- elif value is number -%}{{ value }}
    {%- else -%}{{ po_core.pocore_helpers__string_literal(value) }}
    {%- endif -%}
{%- endmacro %}


{% macro pocore_sql__segment_planning(month_ends, client_segments, people) %}
{%- set insights = po_core.pocore_client_config__module('insights') -%}
{%- set alpha = po_core.pocore_client_config__module('experiment').alpha | float -%}
{%- set test_z = po_core.pocore_helpers__z(1 - alpha / 2) + po_core.pocore_helpers__z(insights.power | float) -%}
{%- set segments = po_core.pocore_sql__segment_list(client_segments) -%}
{%- set month_end_columns = [] -%}
{%- if execute -%}
    {%- for column in adapter.get_columns_in_relation(month_ends) -%}
        {%- do month_end_columns.append(column.name | lower) -%}
    {%- endfor -%}
{%- endif -%}
{%- set with_boxes = segments | selectattr('boxes') | list -%}

with

month_ends as (select * from {{ month_ends }}),

client_segments as (select * from {{ client_segments }}),

people as (select * from {{ people }}),

latest as (select max(month_end_date) as month_end_date from month_ends),

segments as (
    {%- for s in segments %}
    select {{ po_core.pocore_helpers__string_literal(s.id) }} as segment_id,
           {{ po_core.pocore_helpers__string_literal(s.kind) }} as segment_kind,
           {{ po_core.pocore_helpers__string_literal(s.label) }} as segment_label,
           {{ po_core.pocore_helpers__string_literal(s.kpi) }} as primary_kpi,
           {{ s.window }} as outcome_window_days,
           {% if s.boxes %}{{ po_core.pocore_helpers__string_literal(tojson(s.boxes, sort_keys=true)) }}{% else %}cast(null as {{ dbt.type_string() }}){% endif %} as start_from_boxes
    {%- if not loop.last %} union all{% endif %}
    {%- endfor %}
),

-- one row per segment x person x month-end the person is in the segment
segment_rows as (

    select
        segments.segment_id,
        month_ends.month_end_date,
        case segments.segment_id
            {%- for s in segments %}
            when '{{ s.id }}' then {% if s.kpi == 'revenue_per_donor' %}0{% else %}month_ends.{{ s.kpi }}_{{ s.window }}d{% endif %}
            {%- endfor %}
        end                                                                     as success,
        case segments.segment_id
            {%- for s in segments %}
            when '{{ s.id }}' then coalesce(month_ends.revenue_{{ s.window }}d, 0)
            {%- endfor %}
        end                                                                     as revenue,
        case segments.segment_id
            {%- for s in segments %}
            when '{{ s.id }}' then case when month_ends.is_complete_{{ s.window }}d then 1 else 0 end
            {%- endfor %}
        end                                                                     as is_complete
    from month_ends
    left join client_segments
        on  client_segments.person_id      = month_ends.person_id
        and client_segments.month_end_date = month_ends.month_end_date
    cross join segments
    where case segments.segment_id
            {%- for s in segments %}
            when '{{ s.id }}' then {{ s.column }}
            {%- endfor %}
          end

),

segment_months as (

    select
        segment_id,
        month_end_date,
        count(*)                                                                as people,
        sum(is_complete)                                                        as people_complete,
        sum(success)                                                            as successes,
        sum(revenue)                                                            as revenue,
        sum(revenue * revenue)                                                  as revenue_squared,
        sum(case when success = 1 then revenue else 0 end)                      as revenue_successes
    from segment_rows
    group by segment_id, month_end_date

),

month_values as (

    select
        segment_months.*,
        segments.primary_kpi,
        segment_months.people_complete = segment_months.people                  as is_complete,
        case when segments.primary_kpi = 'revenue_per_donor'
             then 1.0 * segment_months.revenue / segment_months.people
             else 1.0 * segment_months.successes / segment_months.people
        end                                                                     as value,
        (extract(year from latest.month_end_date) * 12 + extract(month from latest.month_end_date))
            - (extract(year from segment_months.month_end_date) * 12 + extract(month from segment_months.month_end_date))
                                                                                as months_back,
        segment_months.month_end_date = latest.month_end_date                   as is_latest
    from segment_months
    inner join segments
        on segments.segment_id = segment_months.segment_id
    cross join latest

),

month_stats as (

    select
        month_values.*,
        case
            when primary_kpi <> 'revenue_per_donor' then value * (1 - value)
            when people < 2 then 0
            when (revenue_squared - people * value * value) / (people - 1) < 0 then 0
            else (revenue_squared - people * value * value) / (people - 1)
        end                                                                     as variance,
        case
            when primary_kpi = 'revenue_per_donor' or successes = 0 then null
            else 1.0 * revenue_successes / successes
                 - case when people > successes
                        then 1.0 * (revenue - revenue_successes) / (people - successes)
                        else 0 end
        end                                                                     as revenue_gap,
        case when is_complete
             then row_number() over (partition by segment_id, is_complete order by month_end_date desc)
        end                                                                     as finished_rank
    from month_values

),

flagged as (

    select
        month_stats.*,
        is_complete and finished_rank <= {{ insights.baseline_recent_anchors | int }}   as is_recent,
        is_complete and finished_rank <= {{ insights.baseline_typical_months | int }}   as is_typical,
        is_complete and months_back between 11 and 13                                   as is_same_season
    from month_stats

),

pooled as (

    select
        segment_id,
        max(case when is_latest then people end)                                                    as people_now,
        sum(case when is_recent then value * people end)
            / nullif(sum(case when is_recent then people end), 0)                                   as rate_recent,
        sum(case when is_recent then people * (variance + value * value) end)
            / nullif(sum(case when is_recent then people end), 0)                                   as mean_square_recent,
        sum(case when is_typical then value * people end)
            / nullif(sum(case when is_typical then people end), 0)                                  as rate_typical,
        sum(case when is_same_season then value * people end)
            / nullif(sum(case when is_same_season then people end), 0)                              as rate_same_season,
        sum(case when is_same_season then people * (variance + value * value) end)
            / nullif(sum(case when is_same_season then people end), 0)                              as mean_square_same_season,
        min(case when is_typical then value end)                                                    as typical_lowest,
        max(case when is_typical then value end)                                                    as typical_highest,
        sum(case when is_recent and revenue_gap is not null then revenue_gap * people end)
            / nullif(sum(case when is_recent and revenue_gap is not null then people end), 0)       as revenue_per_extra_donor,
        min(case when is_recent then month_end_date end)                                            as recent_from,
        max(case when is_recent then month_end_date end)                                            as recent_to,
        min(case when is_same_season then month_end_date end)                                       as same_season_from,
        max(case when is_same_season then month_end_date end)                                       as same_season_to
    from flagged
    group by segment_id

),

{%- if with_boxes %}

-- "Start from": people at the latest month-end whose values are the segment's boxes, over the report's population
box_counts as (

    select
        segments.segment_id,
        count(*)                                                                as people_matching_boxes
    from month_ends
    inner join people
        on people.person_id = month_ends.person_id
    cross join latest
    cross join segments
    where month_ends.month_end_date = latest.month_end_date
      and people.is_standard_segment_population
      and case segments.segment_id
            {%- for s in with_boxes %}
            when '{{ s.id }}' then
                {%- for dimension, values in s.boxes | dictsort %}
                {{ 'month_ends' if dimension | lower in month_end_columns else 'people' }}.{{ dimension }} in (
                    {%- for v in values %}{{ po_core.pocore_sql__box_value(v) }}{{ ', ' if not loop.last }}{% endfor %})
                {%- if not loop.last %} and{% endif %}
                {%- endfor %}
            {%- endfor %}
            else false
          end
    group by segments.segment_id

),
{%- endif %}

planned as (

    select
        segments.segment_id,
        segments.segment_kind,
        segments.segment_label,
        segments.primary_kpi,
        segments.outcome_window_days,
        segments.start_from_boxes,
        latest.month_end_date,
        coalesce(pooled.people_now, 0)                                          as people_in_segment,
        pooled.rate_recent,
        pooled.rate_typical,
        pooled.rate_same_season,
        case when pooled.rate_same_season is not null then 'same_season'
             when pooled.rate_recent is not null then 'recent' end              as planning_basis,
        coalesce(pooled.rate_same_season, pooled.rate_recent)                   as planning_rate,
        case
            when pooled.rate_same_season is not null
                then pooled.mean_square_same_season - pooled.rate_same_season * pooled.rate_same_season
            when pooled.rate_recent is not null
                then pooled.mean_square_recent - pooled.rate_recent * pooled.rate_recent
        end                                                                     as planning_variance_raw,
        pooled.typical_lowest,
        pooled.typical_highest,
        pooled.revenue_per_extra_donor,
        pooled.recent_from,
        pooled.recent_to,
        pooled.same_season_from,
        pooled.same_season_to,
        {{ insights.holdout_pct | float }}                                     as holdout_pct,
        coalesce(pooled.people_now, 0) * {{ insights.holdout_pct | float }} / 100          as people_holdout,
        coalesce(pooled.people_now, 0) * (100 - {{ insights.holdout_pct | float }}) / 100  as people_test
        {%- if with_boxes %},
        case when segments.start_from_boxes is not null
             then coalesce(box_counts.people_matching_boxes, 0) end            as people_matching_boxes
        {%- else %},
        cast(null as {{ dbt.type_int() }})                                      as people_matching_boxes
        {%- endif %}
    from segments
    cross join latest
    left join pooled
        on pooled.segment_id = segments.segment_id
    {%- if with_boxes %}
    left join box_counts
        on box_counts.segment_id = segments.segment_id
    {%- endif %}

),

tested as (

    select
        planned.*,
        case when planning_variance_raw < 0 then 0 else planning_variance_raw end    as planning_variance
    from planned

),

sized as (

    select
        tested.*,
        case when planning_variance is not null and people_holdout >= 1 and people_test >= 1
             then {{ test_z }} * sqrt(planning_variance * (1 / people_test + 1 / people_holdout))
        end                                                                     as detectable_lift
    from tested

)

select
    segment_id,
    segment_kind,
    segment_label,
    primary_kpi,
    outcome_window_days,
    month_end_date,
    people_in_segment,
    rate_recent,
    rate_typical,
    rate_same_season,
    planning_basis,
    planning_rate,
    holdout_pct,
    people_holdout,
    people_test,
    detectable_lift,
    case when planning_rate > 0 and detectable_lift is not null
              and detectable_lift / planning_rate <= {{ insights.max_plausible_relative_lift | float }}
         then true else false end                                               as is_testable,
    case when (rate_typical > 0 and rate_recent is not null
               and abs(rate_recent - rate_typical) / rate_typical > {{ insights.baseline_instability_threshold | float }})
              or (typical_lowest > 0 and typical_highest / typical_lowest > 2)
         then true else false end                                               as is_unstable,
    revenue_per_extra_donor,
    people_in_segment * 0.01 * revenue_per_extra_donor                          as value_per_point,
    recent_from,
    recent_to,
    same_season_from,
    same_season_to,
    start_from_boxes,
    people_matching_boxes
from sized

{% endmacro %}
