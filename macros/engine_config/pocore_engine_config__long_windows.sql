{#
  The LONG-RUN outcome windows (days after a month-end): 2 and 3 years. FIXED by the engine (they
  become column names, DESIGN §5 rule 6). Kept apart from pocore_engine_config__kpi_windows() on
  purpose: those are TEST windows (baselines, power, test options are built for each); nobody runs
  a 3-year test. These only answer "did they give again, and how much, within N years" (gave and
  revenue), on pocore_foundation__person__month_end and pocore__group__month.
#}

{% macro pocore_engine_config__long_windows() %}
    {{ return([730, 1095]) }}
{% endmacro %}
