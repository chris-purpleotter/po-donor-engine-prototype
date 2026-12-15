{#
  Clamp a value to [low, high], identically on every warehouse (D10 trap 8).

      {{ pocore_helpers__clamp('revenue_uncapped_90d', 0, 1000) }}

  Why not least()/greatest(): their NULL handling differs by warehouse (BigQuery, Snowflake and
  Databricks return NULL if ANY argument is NULL; Postgres, Redshift and DuckDB ignore NULLs),
  and SQL Server only has them from 2022. A plain CASE behaves the same everywhere: a NULL
  input stays NULL.
#}

{% macro pocore_helpers__clamp(expr, low, high) %}
    case
        when {{ expr }} < {{ low }} then {{ low }}
        when {{ expr }} > {{ high }} then {{ high }}
        else {{ expr }}
    end
{%- endmacro %}
