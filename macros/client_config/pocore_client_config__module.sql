{#
  A module's settings: the client's `module__<name>` block laid over the engine's defaults below.
  Clients write only what they change; anything left out keeps its default.

      vars:
        po_core:
          module__group:
            groups: [...]
          module__cohort:
            enabled: false            # optional modules only: switch off without deleting the block
          module__insights:
            client_name: "Acme"

  Optional modules (movement, cohort, insights, experiment) have `enabled` (default true). The required module
  (group) has no `enabled`: the certified group tables, insights and admin depend on it. A setting
  a module doesn't have (a typo, or `enabled` on group) stops the build and lists the real ones.

      pocore_client_config__module('group').groups      -> the client's groups, or []

  The DEFAULTS below are the only place each module's defaults live:
    group     groups [] custom groups, one rule each (v0.14.0: split_by, standard_splits and
              group_sets were removed; write a plain group instead); test planning: alpha 0.05 (two-sided), power 0.8,
              holdout_grid [10, 15, 20, 30], baseline_lookback_months [12, 24],
              baseline_recent_anchors 3 (normal = last N complete month-ends),
              baseline_instability_threshold 0.25 (recent vs pooled gap that flags is_unstable),
              max_plausible_relative_lift 0.5 (is_testable: lift must be <= +50% relative),
              summary_holdout_pct 15 (must be in holdout_grid), summary_default_window_days 180;
              tenure_bands_months [1, 2, 3, 4, 6, 12, 24] (how long people had been in a group:
              joined that month, 1, 2, 3, 4-5, 6-11 months, 1-2 years, 2+ years before)
    movement  enabled
    cohort    enabled; survival_months [2, 6, 12, 24] ("still giving in month N");
              ltv_horizons_months [12, 24, 60] (cumulative revenue per starter through month N);
              value_horizons_months [3, 6, 12, 24, 36] (first-gift cohorts: the ages, in months
              since the first gift, that get a row: value, capped value, second gift, return per $1)
    experiment enabled (and only when experiment_assignments_model is set); tests [] (one per test the
              client ran: id, label, measure (default gave), window_days (default 90; one of the
              measure's windows), held_back_pct (the share they meant to hold back), group_id
              (optional: the group the test was drawn from)); split_tolerance 0.03 (how far the actual
              held-back share may be from held_back_pct before the result is flagged)
    insights  enabled; client_name (default: the client's project name); window_days 180
              (30/90/180/365: the cube's window); holdout_pct 15; min_group_size 5 (smaller
              groups hidden); dimensions (the "Build a group" dropdowns)
#}
{% macro pocore_client_config__module(name) %}
    {%- set defaults = {
        'group': {
            'groups': [],
            'alpha': 0.05,
            'power': 0.8,
            'holdout_grid': [10, 15, 20, 30],
            'baseline_lookback_months': [12, 24],
            'baseline_recent_anchors': 3,
            'baseline_instability_threshold': 0.25,
            'max_plausible_relative_lift': 0.5,
            'summary_holdout_pct': 15,
            'summary_default_window_days': 180,
            'tenure_bands_months': [1, 2, 3, 4, 6, 12, 24],
        },
        'movement': {
            'enabled': true,
        },
        'cohort': {
            'enabled': true,
            'survival_months': [2, 6, 12, 24],
            'ltv_horizons_months': [12, 24, 60],
            'value_horizons_months': [3, 6, 12, 24, 36],
        },
        'experiment': {
            'enabled': true,
            'tests': [],
            'split_tolerance': 0.03,
        },
        'insights': {
            'enabled': true,
            'client_name': project_name,
            'window_days': 180,
            'holdout_pct': 15,
            'min_group_size': 5,
            'dimensions': [
                {'name': 'lifecycle_stage', 'label': 'Lifecycle stage'},
                {'name': 'acquisition_channel', 'label': 'Acquisition channel'},
                {'name': 'region', 'label': 'Region'},
                {'name': 'first_gift_band', 'label': 'First gift'},
                {'name': 'lifetime_giving', 'label': 'Lifetime giving', 'bands': [
                    {'label': '$0 (never given)', 'sql': 'net_giving_lifetime <= 0'},
                    {'label': '$1 - $99', 'sql': 'net_giving_lifetime > 0 and net_giving_lifetime < 100'},
                    {'label': '$100 - $249', 'sql': 'net_giving_lifetime >= 100 and net_giving_lifetime < 250'},
                    {'label': '$250 - $999', 'sql': 'net_giving_lifetime >= 250 and net_giving_lifetime < 1000'},
                    {'label': '$1,000+', 'sql': 'net_giving_lifetime >= 1000'}
                ]}
            ],
        },
    } -%}
    {%- if name not in defaults -%}
        {{ exceptions.raise_compiler_error("po_core: no module '" ~ name ~ "'. Modules: " ~ defaults.keys() | join(', ')) }}
    {%- endif -%}
    {%- set settings = {} -%}
    {%- do settings.update(defaults[name]) -%}
    {%- set client = var('module__' ~ name, {}) or {} -%}
    {%- for key in client -%}
        {%- if name == 'group' and key in ['standard_splits', 'group_sets'] -%}
            {{ exceptions.raise_compiler_error("po_core: module__group." ~ key ~ " was removed in v0.14.0. A group is one rule: write each population you want as its own custom group (e.g. cust_lapsed_f2f_v1 with rule \"lifecycle_stage = 'lapsed' and acquisition_channel = 'Face to Face'\").") }}
        {%- endif -%}
        {%- if key not in defaults[name] -%}
            {{ exceptions.raise_compiler_error("po_core: module__" ~ name ~ " has no setting '" ~ key ~ "'. Settings: " ~ defaults[name].keys() | join(', ')) }}
        {%- endif -%}
    {%- endfor -%}
    {%- do settings.update(client) -%}
    {{ return(settings) }}
{% endmacro %}
