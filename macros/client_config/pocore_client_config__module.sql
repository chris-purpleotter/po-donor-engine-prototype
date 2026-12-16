{#
  A module's settings: the client's vars.po_core.module__<name> block over the defaults below.
  An unknown setting stops the build. Settings:
    cohort      survival_months         months N for "still giving in month N"
                ltv_horizons_months     months N for cumulative revenue per starter
                value_horizons_months   months since first gift that get a first-gift cohort row
    experiment  enabled                 also off unless experiment_assignments_model is set
                tests                   see pocore_client_config__experiment_tests
                split_tolerance         how far the actual control share may be from control_pct before it is flagged
                alpha                   two-sided significance level
    touches     channels                touch channels that get month-end columns (needs touches_model)
                coverage_start          per channel, the date its history starts, e.g. {email: '2023-01-01'};
                                        before it, that channel's columns are null, not 0
    insights    enabled
                client_name
                window_days             30, 90, 180 or 365: the report's outcome window
                holdout_pct             the share held back in test planning
                min_group_size          the report hides groups smaller than this
                dimensions              the "Try a different segment" checkboxes
                power, baseline_recent_anchors, baseline_typical_months, baseline_instability_threshold,
                max_plausible_relative_lift: test planning in the report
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
    {%- if name not in defaults -%}
        {{ exceptions.raise_compiler_error("po_core: no module '" ~ name ~ "'. Modules: " ~ defaults.keys() | join(', ')) }}
    {%- endif -%}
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
