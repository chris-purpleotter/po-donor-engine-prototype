{#
  Long outcome windows in days (2 and 3 years), for gave and revenue on the month-end snapshot.
  Not test windows, so kept apart from pocore_engine_config__kpi_windows.
#}

{% macro pocore_engine_config__long_windows() %}
    {{ return([730, 1095]) }}
{% endmacro %}
