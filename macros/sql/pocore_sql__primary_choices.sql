{#
  Each configured group's primary window and KPI, as SQL rows (group_id, primary_window_days,
  primary_kpi). Join on group_id. Shared by pocore__group and
  pocore__group__month, so both always agree on a group's headline measure.
#}
{% macro pocore_sql__primary_choices() %}
    {% for s in pocore_client_config__all_groups() %}
    select '{{ s.id }}' as group_id, {{ s.primary_window_days }} as primary_window_days, '{{ s.primary_kpi }}' as primary_kpi
    {% if not loop.last %}union all{% endif %}
    {% endfor %}
{% endmacro %}
