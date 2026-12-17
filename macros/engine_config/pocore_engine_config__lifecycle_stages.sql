{#
  Lifecycle stage ids and labels, in display order. The stage logic is in pocore_rollup__person__month_end_lookback.
  Each stage is also a standard segment (is_std_<id>); primary_kpi and primary_window_days are what a test on it
  would aim to move (test planning in foundation__entity__segment).
#}
{% macro pocore_engine_config__lifecycle_stages() %}
    {{ return([
        {'id': 'sustainer',   'label': 'Sustainers (active monthly)',      'primary_kpi': 'retained', 'primary_window_days': 365},
        {'id': 'new',         'label': 'New (first gift in last 90 days)', 'primary_kpi': 'gave',     'primary_window_days': 90},
        {'id': 'active',      'label': 'Active, one-time (gave in last 12 months)', 'primary_kpi': 'gave',     'primary_window_days': 365},
        {'id': 'lapsed',      'label': 'Lapsed (13-24 months)',            'primary_kpi': 'gave',     'primary_window_days': 180},
        {'id': 'deep_lapsed', 'label': 'Deep lapsed (24+ months)',         'primary_kpi': 'gave',     'primary_window_days': 365},
        {'id': 'prospect',    'label': 'Prospects (no gifts yet)',         'primary_kpi': 'gave',     'primary_window_days': 365}
    ]) }}
{% endmacro %}
