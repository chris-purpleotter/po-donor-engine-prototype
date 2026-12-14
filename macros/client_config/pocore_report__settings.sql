{#
  Everything the Supporter Insights report needs that isn't a number (step 4: replaces the insights_settings,
  _dimensions, _measures and _segment_boxes export tables). The report calls it through dbt
  (adapter.execute_macro('pocore_report__settings')); nothing is stored in the warehouse.

    settings      client_name, window_days, holdout_pct, min_group_size (module__insights), revenue_cap,
                  engine_version, as_of (data through), fiscal_year_start_month, test_z (z for the segment
                  module's alpha, two-sided, + z for its power: the test size in "Try a different segment")
    dimensions    the "Try a different segment" checkboxes in order: [{name, label, section, bands: [{label,
                  value, sql}]}] (pocore_client_config__insights_settings)
    measures      how each measure reads in text: [{kpi_id, phrase}] (pocore_engine_config__measures)
    segment_boxes   "Start from": [{segment_id, dimension, value}] (pocore_client_config__segment_boxes, flattened)
#}
{% macro pocore_report__settings() %}
    {%- if not pocore_client_config__module_enabled('insights') -%}
        {{ exceptions.raise_compiler_error("po_core: the insights module is switched off (module__insights.enabled: false)") }}
    {%- endif -%}
    {%- set insights = pocore_client_config__insights_settings() -%}
    {%- set segment_settings = pocore_client_config__module('segment') -%}
    {%- set test_z = pocore_helpers__z(1 - (segment_settings.alpha | float) / 2) + pocore_helpers__z(segment_settings.power | float) -%}
    {%- set measures = [] -%}
    {%- for m in pocore_engine_config__measures() -%}
        {%- do measures.append({'kpi_id': m.id, 'phrase': m.phrase}) -%}
    {%- endfor -%}
    {%- set boxes = [] -%}
    {%- for g in pocore_client_config__segment_boxes() -%}{%- for b in g.boxes -%}{%- for v in b['values'] -%}
        {%- do boxes.append({'segment_id': g.segment_id, 'dimension': b.dimension, 'value': v}) -%}
    {%- endfor -%}{%- endfor -%}{%- endfor -%}
    {{ return({
        'settings': {
            'client_name': insights.client_name,
            'window_days': insights.window_days | int,
            'holdout_pct': insights.holdout_pct | float,
            'min_group_size': insights.min_group_size | int,
            'revenue_cap': var('revenue_cap'),
            'engine_version': pocore_engine_config__version(),
            'as_of': pocore_client_config__as_of_text(),
            'fiscal_year_start_month': var('fiscal_year_start_month') | int,
            'test_z': test_z,
        },
        'dimensions': insights.dimensions,
        'measures': measures,
        'segment_boxes': boxes,
    }) }}
{% endmacro %}
