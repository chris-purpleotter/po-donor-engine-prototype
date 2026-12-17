{#
  The as-of date as SQL text: cast('2026-10-31' as date). It is yesterday (today's data is still loading).
  var('as_of') overrides it, for the integration tests only.
  Returns text, so it works in SQL and in dbt's date macros: {{ dbt.dateadd('day', 1, pocore_client_config__as_of_date()) }}
#}
{% macro pocore_client_config__as_of_date() %}
    {{ return("cast('" ~ po_core.pocore_client_config__as_of_text() ~ "' as date)") }}
{% endmacro %}

{#- The same date as plain text: '2026-10-31'. -#}
{% macro pocore_client_config__as_of_text() %}
    {%- set as_of = var('as_of', none) -%}
    {%- if not as_of -%}
        {%- set as_of = (modules.datetime.date.today() - modules.datetime.timedelta(days=1)).isoformat() -%}
    {%- endif -%}
    {{ return(as_of | string) }}
{% endmacro %}
