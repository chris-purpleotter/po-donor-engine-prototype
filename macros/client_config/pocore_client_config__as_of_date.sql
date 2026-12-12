{#
  The as-of date as SQL text: cast('2026-10-31' as date). as_of means DATA THROUGH: the last date the
  client's data is complete. It is YESTERDAY, the day the build runs minus one (today is still loading).
  Clients set nothing. Nothing dated after it enters the engine, and an outcome window only counts as
  complete once it has ended by then. A report period (e.g. "November") is a filter in the query.
  History needs no re-run as of an old date: the month-end tables keep every past month-end.

  var('as_of') still wins when set: only so the integration tests can freeze "today" on fixed seeds.

  Returns SQL TEXT, not a date value, so it can go straight into SQL or into dbt's date macros:
      where gift_date <= {{ pocore_client_config__as_of_date() }}
      {{ dbt.dateadd('day', 1, pocore_client_config__as_of_date()) }}
  (`~` joins strings in Jinja: "cast('" ~ '2026-10-31' ~ "' as date)".)
#}
{% macro pocore_client_config__as_of_date() %}
    {{ return("cast('" ~ pocore_client_config__as_of_text() ~ "' as date)") }}
{% endmacro %}

{#- The same date as plain text, '2026-10-31' (for a value written into a table, e.g. the report settings). -#}
{% macro pocore_client_config__as_of_text() %}
    {%- set as_of = var('as_of', none) -%}
    {%- if not as_of -%}
        {%- set as_of = (modules.datetime.date.today() - modules.datetime.timedelta(days=1)).isoformat() -%}
    {%- endif -%}
    {{ return(as_of | string) }}
{% endmacro %}
