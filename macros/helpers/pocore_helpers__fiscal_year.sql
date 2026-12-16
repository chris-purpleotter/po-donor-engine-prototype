{#
  The fiscal year of a date, named by the calendar year it ends in (var fiscal_year_start_month;
  start 4: Apr 2025 - Mar 2026 is FY2026). Returns an integer SQL expression.
#}

{% macro pocore_helpers__fiscal_year(date_expr) %}
    {%- set start = var('fiscal_year_start_month') | int -%}
    {%- if start == 1 -%}
        extract(year from {{ date_expr }})
    {%- else -%}
        {#- Shift forward so the fiscal year's first month lands in January of the year it ends in. -#}
        extract(year from cast({{ dbt.dateadd('month', 13 - start, date_expr) }} as date))
    {%- endif -%}
{% endmacro %}
