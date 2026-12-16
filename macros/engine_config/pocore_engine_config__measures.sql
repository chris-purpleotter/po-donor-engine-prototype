{#
  The yes/no outcome measures. id names the columns ({id}_{N}d, computed in
  pocore_rollup__person__month_end_lookahead); phrase is the report's wording ({days} is replaced).
#}

{% macro pocore_engine_config__measures() %}
    {{ return([
        {'id': 'gave',            'phrase': 'gave within {days} days'},
        {'id': 'started_monthly', 'phrase': 'started monthly giving within {days} days'},
        {'id': 'retained',        'phrase': 'still giving monthly after {days} days'}
    ]) }}
{% endmacro %}
