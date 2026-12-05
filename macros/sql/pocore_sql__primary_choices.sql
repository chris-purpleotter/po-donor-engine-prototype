{#
  Each configured group's primary window and KPI, as SQL rows (group_id, primary_window_days,
  primary_kpi), written out at compile time from pocore_client_config__all_groups() (one
  SELECT per group, glued with UNION ALL). Join on group_id. Shared by pocore__group (via
  pocore_sql__group_summary) and pocore__group__month, so both always agree on a group's
  headline measure.
#}
{% macro pocore_sql__primary_choices() %}
    {% for group in pocore_client_config__all_groups() %}
    select '{{ group.id }}' as group_id, {{ group.primary_window_days }} as primary_window_days, '{{ group.primary_kpi }}' as primary_kpi
    {% if not loop.last %}union all{% endif %}
    {% endfor %}
{% endmacro %}
