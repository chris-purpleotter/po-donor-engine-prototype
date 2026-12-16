{#- The report checks this version. Keep in step with dbt_project.yml. -#}
{% macro pocore_engine_config__version() %}{{ return('0.23.0') }}{% endmacro %}
