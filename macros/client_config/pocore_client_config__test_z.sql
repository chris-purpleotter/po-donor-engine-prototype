{#- z for the two-sided significance level (module__experiment.alpha) + z for power (module__insights.power):
    the multiplier in every "smallest change a test could prove". 2.801585 at the defaults. -#}
{% macro pocore_client_config__test_z() %}
    {%- set alpha = pocore_client_config__module('experiment').alpha | float -%}
    {%- set power = pocore_client_config__module('insights').power | float -%}
    {{ return(pocore_helpers__z(1 - alpha / 2) + pocore_helpers__z(power)) }}
{% endmacro %}
