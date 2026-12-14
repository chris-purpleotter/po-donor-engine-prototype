{#
  Each configured segment's primary window and KPI, as SQL rows (segment_id, primary_window_days,
  primary_kpi), written out at compile time from pocore_client_config__all_segments() (one
  SELECT per segment, glued with UNION ALL). Join on segment_id. Shared by pocore__segment (via
  pocore_sql__segment_summary) and pocore__group__month, so both always agree on a segment's
  headline measure.
#}
{% macro pocore_sql__primary_choices() %}
    {% for segment in pocore_client_config__all_segments() %}
    select '{{ segment.id }}' as segment_id, {{ segment.primary_window_days }} as primary_window_days, '{{ segment.primary_kpi }}' as primary_kpi
    {% if not loop.last %}union all{% endif %}
    {% endfor %}
{% endmacro %}
