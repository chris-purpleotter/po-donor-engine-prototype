{#
  A module's settings: the client's `module__<name>` block laid over the engine's defaults below.
  Clients write only what they change; anything left out keeps its default.

      vars:
        po_core:
          module__cohort:
            survival_months: [2, 6, 12, 24]
          module__insights:
            enabled: false            # insights and experiment only: switch off without deleting the block
            client_name: "Acme"

  insights and experiment have `enabled` (default true). cohort has no switch: its tables are always built
  (even with no monthly donors). A setting a module doesn't have (a typo, or `enabled` on cohort) stops the
  build and lists the real ones.

  Segments are not engine settings (the segment module retired): each is a true / false column in the client's
  project's client_segments (the standard ones are is_std_*_v1 on pocore__snapshot__person_month_end) with a saved query named
  segment_<id> (SPEC §6.7).

  The DEFAULTS below are the only place each module's defaults live:
    cohort    survival_months [2, 6, 12, 24] ("still giving in month N");
              ltv_horizons_months [12, 24, 60] (cumulative revenue per starter through month N);
              value_horizons_months [3, 6, 12, 24, 36] (first-gift cohorts: the ages, in months
              since the first gift, that get a row: value, capped value, second gift)
    experiment enabled (and only when experiment_assignments_model is set); tests [] (one per test the
              client ran: id, label, measure (default gave), window_days (default 90; one of the
              measure's windows), control_pct (the share they meant to hold back), segment_id
              (optional: the segment the test was drawn from)); split_tolerance 0.03 (how far the actual
              control share may be from control_pct before the result is flagged); alpha 0.05 (two-sided:
              the readout's confidence range, and test planning's significance level)
    touches   channels [] (the touch channels that get month-end columns: <channel>_count_3m, <channel>_count_12m,
              days_since_last_<channel>; only with touches_model); coverage_start {} (per channel, the date its
              history really starts, e.g. {email: '2023-01-01'}; default the channel's earliest touch). Before
              it, that channel's columns are null, never 0.
    insights  enabled; client_name (default: the client's project name); window_days 180
              (30/90/180/365: the cube's window, and a segment's test window when its saved query names
              none); holdout_pct 15 (the share held back in test planning); min_group_size 5 (smaller
              segments hidden); dimensions (the "Build a segment" checkboxes: name, label, section; default
              lifecycle stage, lifetime giving band, first gift band: columns every client has).
              Test planning (pocore-insights planning.py): power 0.8; baseline_recent_anchors 3 (normal =
              the last N finished month-ends); baseline_typical_months 12 (typical = the last N finished
              month-ends); baseline_instability_threshold 0.25 (recent vs typical gap that flags
              is_unstable); max_plausible_relative_lift 0.5 (is_testable: the detectable lift is at most
              +50% relative)
#}
{% macro pocore_client_config__module(name) %}
    {%- set defaults = {
        'cohort': {
            'survival_months': [2, 6, 12, 24],
            'ltv_horizons_months': [12, 24, 60],
            'value_horizons_months': [3, 6, 12, 24, 36],
        },
        'experiment': {
            'enabled': true,
            'tests': [],
            'split_tolerance': 0.03,
            'alpha': 0.05,
        },
        'touches': {
            'channels': [],
            'coverage_start': {},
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
            'power': 0.8,
            'baseline_recent_anchors': 3,
            'baseline_typical_months': 12,
            'baseline_instability_threshold': 0.25,
            'max_plausible_relative_lift': 0.5,
        },
    } -%}
    {#- Migration guard (remove in the release after next): the segment module retired. module__group is its 0.20 name. -#}
    {%- if var('module__segment', none) is not none or var('module__group', none) is not none or name in ['segment', 'group'] -%}
        {{ exceptions.raise_compiler_error("po_core: the segment module retired (module__segment / module__group). Each segment is now a true / false column in your project (the standard ones are is_std_*_v1 on pocore__snapshot__person_month_end; copy _foundation__segments.yml from integration_reference/; your own go in client_segments with a segment_cust_<name>_v1 saved query whose config.meta holds primary_kpi, primary_window_days and boxes): see SPEC §6.7 and the CHANGELOG. Its settings moved: alpha -> module__experiment; power, baseline_recent_anchors, baseline_lookback_months (first number -> baseline_typical_months), baseline_instability_threshold, max_plausible_relative_lift -> module__insights; summary_holdout_pct -> module__insights.holdout_pct; summary_default_window_days -> module__insights.window_days; holdout_grid and tenure_bands_months are gone. Delete the module__segment block.") }}
    {%- endif -%}
    {%- if name not in defaults -%}
        {{ exceptions.raise_compiler_error("po_core: no module '" ~ name ~ "'. Modules: " ~ defaults.keys() | join(', ')) }}
    {%- endif -%}
    {#- Start from a copy of the defaults, check every client key exists, then lay the client's values on top. -#}
    {%- set settings = {} -%}
    {%- do settings.update(defaults[name]) -%}
    {%- set client = var('module__' ~ name, {}) or {} -%}
    {%- for key in client -%}
        {%- if key not in defaults[name] -%}
            {{ exceptions.raise_compiler_error("po_core: module__" ~ name ~ " has no setting '" ~ key ~ "'. Settings: " ~ defaults[name].keys() | join(', ')) }}
        {%- endif -%}
    {%- endfor -%}
    {%- do settings.update(client) -%}
    {{ return(settings) }}
{% endmacro %}
