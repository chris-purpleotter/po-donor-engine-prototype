{#
  The engine's yes/no outcome measures: the ONE list. Adding a measure means adding it here, computing its
  {id}_{N}d outcome columns in pocore_rollup__person__month_end_lookahead, and carrying them through
  pocore__snapshot__person_month_end; experiments (module__experiment measure) and the report's wording read this list.

    id       the measure id used in config and in column names (gave_90d ...)
    phrase   how it reads with a window ({days} is replaced): "gave within 90 days"

  Windows per measure come from pocore_engine_config__kpi_windows(id). Revenue (revenue_per_donor) is not a
  yes/no measure: it is reported alongside every measure.
#}

{% macro pocore_engine_config__measures() %}
    {{ return([
        {'id': 'gave',            'phrase': 'gave within {days} days'},
        {'id': 'started_monthly', 'phrase': 'started monthly giving within {days} days'},
        {'id': 'retained',        'phrase': 'still giving monthly after {days} days'}
    ]) }}
{% endmacro %}
