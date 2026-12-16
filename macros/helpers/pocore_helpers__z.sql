{#
  Standard-normal quantile for a probability, from a lookup table (no inverse-normal in SQL or dbt Jinja).
  pocore_helpers__z(0.975) -> 1.959964. A missing value fails the build: add a row.
#}

{% macro pocore_helpers__z(probability) %}
    {%- set table = {
        '0.800': 0.841621, '0.850': 1.036433, '0.900': 1.281552,
        '0.950': 1.644854, '0.975': 1.959964, '0.990': 2.326348, '0.995': 2.575829
    } -%}
    {%- set key = '%.3f' | format(probability | float) -%}
    {%- if key not in table -%}
        {{ exceptions.raise_compiler_error("po_core: no z-value for probability " ~ key ~ " (supported: " ~ (table.keys() | list | sort | join(', ')) ~ "). Add it to macros/helpers/pocore_helpers__z.sql.") }}
    {%- endif -%}
    {{ return(table[key]) }}
{% endmacro %}
