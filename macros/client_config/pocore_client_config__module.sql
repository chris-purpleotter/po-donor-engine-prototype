{#
  A module's settings: the client's `module__<name>` block laid over the engine's defaults below.
  Clients write only what they change; anything left out keeps its default.

      vars:
        po_core:
          module__segment:
            segments: [...]
          module__insights:
            enabled: false            # insights and experiment only: switch off without deleting the block
            client_name: "Acme"

  insights and experiment have `enabled` (default true). segment and cohort have no switch: their tables are
  always built (cohort's foundation tables are built even with no monthly donors). A setting a module doesn't
  have (a typo, or `enabled` on cohort) stops the build and lists the real ones.

      pocore_client_config__module('segment').segments      -> the client's segments, or []

  The DEFAULTS below are the only place each module's defaults live:
    segment     segments [] custom segments, one rule each (see pocore_client_config__all_segments);
              test planning (pocore_segment__power): alpha 0.05 (two-sided), power 0.8,
              holdout_grid [10, 15, 20, 30], baseline_lookback_months [12, 24],
              baseline_recent_anchors 3 (normal = last N complete month-ends),
              baseline_instability_threshold 0.25 (recent vs pooled gap that flags is_unstable),
              max_plausible_relative_lift 0.5 (is_testable: lift must be <= +50% relative),
              summary_holdout_pct 15 (must be in holdout_grid), summary_default_window_days 180;
              tenure_bands_months [1, 2, 3, 4, 6, 12, 24] (how long people had been in a segment:
              joined that month, 1, 2, 3, 4-5, 6-11 months, 1-2 years, 2+ years before)
    cohort    survival_months [2, 6, 12, 24] ("still giving in month N");
              ltv_horizons_months [12, 24, 60] (cumulative revenue per starter through month N);
              value_horizons_months [3, 6, 12, 24, 36] (first-gift cohorts: the ages, in months
              since the first gift, that get a row: value, capped value, second gift)
    experiment enabled (and only when experiment_assignments_model is set); tests [] (one per test the
              client ran: id, label, measure (default gave), window_days (default 90; one of the
              measure's windows), control_pct (the share they meant to hold back), segment_id
              (optional: the segment the test was drawn from)); split_tolerance 0.03 (how far the actual
              control share may be from control_pct before the result is flagged)
    insights  enabled; client_name (default: the client's project name); window_days 180
              (30/90/180/365: the cube's window); holdout_pct 15; min_group_size 5 (smaller
              segments hidden); dimensions (the "Build a segment" checkboxes: name, label, section; default
              lifecycle stage, lifetime giving band, first gift band: columns every client has)
#}
{% macro pocore_client_config__module(name) %}
    {%- set defaults = {
        'segment': {
            'segments': [],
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
        'cohort': {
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
                {'name': 'lifetime_giving_band', 'label': 'Lifetime giving'},
                {'name': 'first_gift_band', 'label': 'First gift'}
            ],
        },
    } -%}
    {#- Migration guard (0.21.0): groups are segments, all the way down. -#}
    {%- if var('module__group', none) is not none -%}
        {{ exceptions.raise_compiler_error("po_core: module__group was renamed module__segment in 0.21.0, and its `groups` list `segments`: rename both in your dbt_project.yml.") }}
    {%- endif -%}
    {%- if name not in defaults -%}
        {{ exceptions.raise_compiler_error("po_core: no module '" ~ name ~ "'. Modules: " ~ defaults.keys() | join(', ')) }}
    {%- endif -%}
    {#- Start from a copy of the defaults, check every client key exists, then lay the client's values on top. -#}
    {%- set settings = {} -%}
    {%- do settings.update(defaults[name]) -%}
    {%- set client = var('module__' ~ name, {}) or {} -%}
    {%- for key in client -%}
        {#- Migration guard: settings removed in v0.14.0 get a specific message, not just "no setting". -#}
        {%- if name == 'segment' and key == 'groups' -%}
            {{ exceptions.raise_compiler_error("po_core: module__segment.groups was renamed segments in 0.21.0: rename the list.") }}
        {%- endif -%}
        {%- if name == 'segment' and key in ['standard_splits', 'group_sets'] -%}
            {{ exceptions.raise_compiler_error("po_core: module__segment." ~ key ~ " was removed in v0.14.0. A segment is one rule: write each population you want as its own custom segment (e.g. cust_lapsed_f2f_v1 with rule \"lifecycle_stage = 'lapsed' and acquisition_channel = 'Face to Face'\").") }}
        {%- endif -%}
        {%- if name == 'cohort' and key == 'enabled' -%}
            {{ exceptions.raise_compiler_error("po_core: module__cohort.enabled was removed in step 4 of DESIGN_foundation_semantic.md: the cohort tables are foundation tables, always built (the old summary tables it switched are gone). Delete the setting.") }}
        {%- endif -%}
        {%- if key not in defaults[name] -%}
            {{ exceptions.raise_compiler_error("po_core: module__" ~ name ~ " has no setting '" ~ key ~ "'. Settings: " ~ defaults[name].keys() | join(', ')) }}
        {%- endif -%}
    {%- endfor -%}
    {%- do settings.update(client) -%}
    {{ return(settings) }}
{% endmacro %}
