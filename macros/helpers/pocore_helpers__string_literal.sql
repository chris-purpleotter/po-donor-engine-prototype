{#
  A SQL string literal for a config value. BigQuery has no '' escape (it reads two literals), so it gets \'.
#}

{% macro pocore_helpers__string_literal(value) %}
    {{- return(adapter.dispatch('pocore_helpers__string_literal', 'po_core')(value)) -}}
{% endmacro %}

{% macro default__pocore_helpers__string_literal(value) -%}
    '{{ value | replace("'", "''") }}'
{%- endmacro %}

{% macro bigquery__pocore_helpers__string_literal(value) -%}
    '{{ value | replace("\\", "\\\\") | replace("'", "\\'") }}'
{%- endmacro %}
