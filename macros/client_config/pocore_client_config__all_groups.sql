{#
  Every group the engine builds: the standard groups (pocore_engine_config__standard_groups)
  followed by the client's custom ones (module__group.groups), each normalised to
  {id, label, rule, primary_window_days, primary_kpi, boxes} with defaults filled in:
    primary_window_days  default summary_default_window_days (checked in pocore_sql__group_summary)
    primary_kpi          default 'gave'; must be an id in pocore_engine_config__measures()
    boxes (v0.19.0, optional)  {dimension: [values]}, the report checkboxes that make up the
                         group exactly (lifecycle_stage by stage id, band columns by band label).
                         See pocore_client_config__group_boxes.
  Group id naming (std_ / cust_ prefix, _vN suffix, no duplicates) is checked in
  pocore_foundation__person__group__month_end.
#}
{% macro pocore_client_config__all_groups() %}
    {%- set out = [] -%}
    {%- set standard = pocore_engine_config__standard_groups() -%}
    {%- for group in standard + pocore_client_config__module('group').groups -%}
        {#- Migration guard: split_by was removed in v0.14.0; fail with a specific message. -#}
        {%- if group.get('split_by') -%}
            {{ exceptions.raise_compiler_error("po_core: group " ~ group.id ~ " has split_by, which was removed in v0.14.0. A group is one rule: write each value you want as its own custom group.") }}
        {%- endif -%}
        {%- do out.append({
            'id': group.id,
            'label': group.label,
            'rule': group.rule,
            'primary_window_days': group.get('primary_window_days', pocore_client_config__module('group').summary_default_window_days),
            'primary_kpi': group.get('primary_kpi', 'gave'),
            'boxes': group.get('boxes')
        }) -%}
        {%- if group.get('boxes') is not none and (group.boxes is not mapping or group.boxes | length == 0) -%}
            {{ exceptions.raise_compiler_error("po_core: group " ~ group.id ~ " boxes must be {dimension: [values]}") }}
        {%- endif -%}
        {%- if out[-1].primary_kpi not in pocore_engine_config__measure_ids() -%}
            {{ exceptions.raise_compiler_error("po_core: group " ~ group.id ~ " primary_kpi must be one of " ~ pocore_engine_config__measure_ids() | join(', ') ~ ", got '" ~ out[-1].primary_kpi ~ "'") }}
        {%- endif -%}
    {%- endfor -%}
    {{ return(out) }}
{% endmacro %}
