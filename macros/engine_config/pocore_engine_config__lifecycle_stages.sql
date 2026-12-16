{#
  Lifecycle stage ids and labels, in display order. The stage logic is in pocore_rollup__person__month_end_lookback.
#}
{% macro pocore_engine_config__lifecycle_stages() %}
    {{ return([
        {'id': 'sustainer',   'label': 'Sustainers (active monthly)'},
        {'id': 'new',         'label': 'New (first gift in last 90 days)'},
        {'id': 'active',      'label': 'Active (gave in last 12 months)'},
        {'id': 'lapsed',      'label': 'Lapsed (13-24 months)'},
        {'id': 'deep_lapsed', 'label': 'Deep lapsed (24+ months)'},
        {'id': 'prospect',    'label': 'Prospects (no gifts yet)'}
    ]) }}
{% endmacro %}
