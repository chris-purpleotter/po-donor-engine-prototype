{#
  The fiscal year a date falls in, named by the calendar year the fiscal year ENDS in
  (the common nonprofit convention: FY2026 = Apr 2025 - Mar 2026 when it starts in April).

  var fiscal_year_start_month: 1 = calendar year (default), 4 = April, 7 = July, ...

      pocore_helpers__fiscal_year('gift_date')   ->   SQL expression returning an integer year
#}

{% macro pocore_helpers__fiscal_year(date_expr) %}
    {%- set start = var('fiscal_year_start_month') | int -%}
    {%- if start == 1 -%}
        extract(year from {{ date_expr }})
    {%- else -%}
        {#- Shift forward (13 - start) months so the fiscal year's first month lands in January of the
            year it ends in, then take the calendar year. start = 4: Apr 2025 + 9 months = Jan 2026,
            Mar 2026 + 9 months = Dec 2026, so Apr 2025 - Mar 2026 is FY2026. -#}
        extract(year from cast({{ dbt.dateadd('month', 13 - start, date_expr) }} as date))
    {%- endif -%}
{% endmacro %}
