{#
  Everything the Supporter Insights report needs that isn't a number (step 4: replaces the insights_settings,
  _dimensions and _measures export tables). The report calls it through dbt
  (adapter.execute_macro('pocore_report__settings')); nothing is stored in the warehouse.

    settings      client_name, window_days, holdout_pct, min_group_size (module__insights), revenue_cap,
                  engine_version, as_of (data through), fiscal_year_start_month, test_z (z for
                  module__experiment.alpha, two-sided, + z for module__insights.power: every test size in the
                  report), and test planning's baseline settings (module__insights: baseline_recent_anchors,
                  baseline_typical_months, baseline_instability_threshold, max_plausible_relative_lift)
    dimensions    the "Try a different segment" checkboxes in order: [{name, label, section, bands: [{label,
                  value, sql}]}] (pocore_client_config__insights_settings)
    measures      how each measure reads in text: [{kpi_id, phrase}] (pocore_engine_config__measures)
  Segments, and their "Start from" boxes, are the client's segment_<id> saved queries (pocore-insights planning.py).
#}
{% macro pocore_report__settings() %}
    {%- if not pocore_client_config__module_enabled('insights') -%}
        {{ exceptions.raise_compiler_error("po_core: the insights module is switched off (module__insights.enabled: false)") }}
    {%- endif -%}
    {%- set insights = pocore_client_config__insights_settings() -%}
    {%- set alpha = pocore_client_config__module('experiment').alpha | float -%}
    {%- set test_z = pocore_helpers__z(1 - alpha / 2) + pocore_helpers__z(insights.power | float) -%}
    {%- set measures = [] -%}
    {%- for m in pocore_engine_config__measures() -%}
        {%- do measures.append({'kpi_id': m.id, 'phrase': m.phrase}) -%}
    {%- endfor -%}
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
            'baseline_recent_anchors': insights.baseline_recent_anchors | int,
            'baseline_typical_months': insights.baseline_typical_months | int,
            'baseline_instability_threshold': insights.baseline_instability_threshold | float,
            'max_plausible_relative_lift': insights.max_plausible_relative_lift | float,
        },
        'dimensions': insights.dimensions,
        'measures': measures,
    }) }}
{% endmacro %}
