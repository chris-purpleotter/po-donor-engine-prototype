{#
  The engine's standard groups (SPEC §5a). Identical for every client; changing a
  rule means a new _vN id and a MAJOR release (D12). Clients add their own with the
  `groups` var (ids prefixed `cust_`).

  Each group: id, label, rule (a SQL WHERE condition over pocore_rollup__person__month_end_lookback
  columns), and primary_window_days — the window that matters most for that group,
  used for the headline numbers in the group summaries (pocore__group__month, pocore_sql__group_summary):
    new -> 90 (second gift), lapsed -> 180 (reactivation), others -> 365 (retention).
  primary_kpi (optional, default 'gave'): the KPI those headline numbers use. Sustainers use
  'retained' (still an active sustainer at the end of the window); for everyone else the
  question is whether they gave a qualifying gift.
  boxes (v0.19.0, optional): the report checkboxes that make up the group exactly ({dimension: [values]}),
  for "Start from" in the report; a test checks the counts agree (pocore_group_boxes_match).
  The default filter (individuals, not deceased) is added by pocore_foundation__person__group__month_end.
#}

{% macro pocore_engine_config__standard_groups() %}
    {{ return([
        {'id': 'std_prospect_v1',    'label': 'Prospects (no gifts yet)',               'rule': "lifecycle_stage = 'prospect'",    'primary_window_days': 365, 'boxes': {'lifecycle_stage': ['prospect']}},
        {'id': 'std_new_v1',         'label': 'New donors (first gift < 90 days)',      'rule': "lifecycle_stage = 'new'",         'primary_window_days': 90, 'boxes': {'lifecycle_stage': ['new']}},
        {'id': 'std_active_v1',      'label': 'Active donors (gave in last 12 months)', 'rule': "lifecycle_stage = 'active'",      'primary_window_days': 365, 'boxes': {'lifecycle_stage': ['active']}},
        {'id': 'std_lapsed_v1',      'label': 'Lapsed donors (13-24 months)',           'rule': "lifecycle_stage = 'lapsed'",      'primary_window_days': 180, 'boxes': {'lifecycle_stage': ['lapsed']}},
        {'id': 'std_deep_lapsed_v1', 'label': 'Deep lapsed donors (24+ months)',        'rule': "lifecycle_stage = 'deep_lapsed'", 'primary_window_days': 365, 'boxes': {'lifecycle_stage': ['deep_lapsed']}},
        {'id': 'std_sustainer_v1',   'label': 'Sustainers (active monthly donors)',     'rule': "lifecycle_stage = 'sustainer'",   'primary_window_days': 365, 'primary_kpi': 'retained', 'boxes': {'lifecycle_stage': ['sustainer']}}
    ]) }}
{% endmacro %}
