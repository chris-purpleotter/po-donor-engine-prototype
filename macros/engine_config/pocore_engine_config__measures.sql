{#
  The yes/no outcome measures. id names the columns ({id}_{N}d, computed in
  pocore_rollup__person__month_end_lookahead).
#}

{% macro pocore_engine_config__measures() %}
    {{ return([
        {'id': 'gave'},
        {'id': 'started_monthly'},
        {'id': 'retained'}
    ]) }}
{% endmacro %}
