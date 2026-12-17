{#
  The Supporter Insights settings: pocore_client_config__module('insights'), checked.
#}

{% macro pocore_client_config__insights_settings() %}
    {%- set settings = pocore_client_config__module('insights') -%}
    {%- if (settings.window_days | int) not in pocore_engine_config__kpi_windows() -%}
        {{ exceptions.raise_compiler_error("po_core: insights.window_days must be one of " ~ pocore_engine_config__kpi_windows() ~ ", got " ~ settings.window_days) }}
    {%- endif -%}
    {{ return(settings) }}
{% endmacro %}
