{#
  Every segment the engine builds: the standard segments (pocore_engine_config__standard_segments)
  followed by the client's custom ones (module__segment.segments), each normalised to
  {id, label, rule, primary_window_days, primary_kpi, boxes} with defaults filled in:
    primary_window_days  default summary_default_window_days (checked in pocore_sql__segment_summary)
    primary_kpi          default 'gave'; must be an id in pocore_engine_config__measures()
    boxes (v0.19.0, optional)  {dimension: [values]}, the report checkboxes that make up the
                         segment exactly (lifecycle_stage by stage id, band columns by band label).
                         See pocore_client_config__segment_boxes.
  Segment id naming (std_ / cust_ prefix, _vN suffix, no duplicates) is checked in
  pocore__person__segment__month_end.
#}
{% macro pocore_client_config__all_segments() %}
    {%- set out = [] -%}
    {%- set standard = pocore_engine_config__standard_segments() -%}
    {%- for segment in standard + pocore_client_config__module('segment').segments -%}
        {#- Migration guard: split_by was removed in v0.14.0; fail with a specific message. -#}
        {%- if segment.get('split_by') -%}
            {{ exceptions.raise_compiler_error("po_core: segment " ~ segment.id ~ " has split_by, which was removed in v0.14.0. A segment is one rule: write each value you want as its own custom segment.") }}
        {%- endif -%}
        {%- do out.append({
            'id': segment.id,
            'label': segment.label,
            'rule': segment.rule,
            'primary_window_days': segment.get('primary_window_days', pocore_client_config__module('segment').summary_default_window_days),
            'primary_kpi': segment.get('primary_kpi', 'gave'),
            'boxes': segment.get('boxes')
        }) -%}
        {%- if segment.get('boxes') is not none and (segment.boxes is not mapping or segment.boxes | length == 0) -%}
            {{ exceptions.raise_compiler_error("po_core: segment " ~ segment.id ~ " boxes must be {dimension: [values]}") }}
        {%- endif -%}
        {%- if out[-1].primary_kpi not in pocore_engine_config__measure_ids() -%}
            {{ exceptions.raise_compiler_error("po_core: segment " ~ segment.id ~ " primary_kpi must be one of " ~ pocore_engine_config__measure_ids() | join(', ') ~ ", got '" ~ out[-1].primary_kpi ~ "'") }}
        {%- endif -%}
    {%- endfor -%}
    {{ return(out) }}
{% endmacro %}
