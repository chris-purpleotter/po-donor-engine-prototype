{#
  Every group the engine builds: standard + the client's custom `groups` var.
  Custom groups may set primary_window_days (otherwise summary_default_window_days) and
  primary_kpi (any id in pocore_engine_config__measures(); otherwise 'gave').
  boxes (v0.19.0, optional): {dimension: [values]}, the report checkboxes that make up the group exactly
  (lifecycle_stage by stage id, band columns by band label). See pocore_client_config__group_boxes.
#}
{% macro pocore_client_config__all_groups() %}
    {%- set out = [] -%}
    {%- set standard = pocore_engine_config__standard_groups() -%}
    {%- for s in standard + pocore_client_config__module('group').groups -%}
        {%- if s.get('split_by') -%}
            {{ exceptions.raise_compiler_error("po_core: group " ~ s.id ~ " has split_by, which was removed in v0.14.0. A group is one rule: write each value you want as its own custom group.") }}
        {%- endif -%}
        {%- do out.append({
            'id': s.id,
            'label': s.label,
            'rule': s.rule,
            'primary_window_days': s.get('primary_window_days', pocore_client_config__module('group').summary_default_window_days),
            'primary_kpi': s.get('primary_kpi', 'gave'),
            'boxes': s.get('boxes')
        }) -%}
        {%- if s.get('boxes') is not none and (s.boxes is not mapping or s.boxes | length == 0) -%}
            {{ exceptions.raise_compiler_error("po_core: group " ~ s.id ~ " boxes must be {dimension: [values]}") }}
        {%- endif -%}
        {%- if out[-1].primary_kpi not in pocore_engine_config__measure_ids() -%}
            {{ exceptions.raise_compiler_error("po_core: group " ~ s.id ~ " primary_kpi must be one of " ~ pocore_engine_config__measure_ids() | join(', ') ~ ", got '" ~ out[-1].primary_kpi ~ "'") }}
        {%- endif -%}
    {%- endfor -%}
    {{ return(out) }}
{% endmacro %}
