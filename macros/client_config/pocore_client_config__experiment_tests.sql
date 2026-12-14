{#
  The client's tests (module__experiment.tests), checked and with defaults filled in (v0.18.0).

      module__experiment:
        tests:
          - id: ye_appeal_2025          # required, unique: matches experiment_id in the assignments input
            label: "Year-end appeal 2025"  # required
            measure: gave               # optional, default gave (one of the engine's measures)
            window_days: 90             # optional, default 90 (one of the measure's windows)
            control_pct: 10             # required: the percent they meant to put in the control (0 < pct < 100)
            segment_id: std_lapsed        # optional: the segment the list was drawn from

  Returns a list of dicts with every key present (segment_id may be none). Anything wrong stops the
  build and says what: an unknown setting, a missing id or label, a repeated id, a measure the engine
  doesn't know, a window that measure doesn't have, or control_pct outside (0, 100).
#}
{% macro pocore_client_config__experiment_tests() %}
    {%- set tests = pocore_client_config__module('experiment').tests or [] -%}
    {%- set allowed = ['id', 'label', 'measure', 'window_days', 'control_pct', 'segment_id'] -%}
    {%- set out = [] -%}
    {%- set seen = [] -%}
    {%- for t in tests -%}
        {%- for key in t -%}
            {%- if key == 'group_id' -%}
                {{ exceptions.raise_compiler_error("po_core: module__experiment test '" ~ t.get('id') ~ "': group_id was renamed segment_id in 0.21.0 (groups are segments now). Rename the setting.") }}
            {%- endif -%}
            {%- if key not in allowed -%}
                {{ exceptions.raise_compiler_error("po_core: module__experiment test '" ~ t.get('id') ~ "' has no setting '" ~ key ~ "'. Settings: " ~ allowed | join(', ')) }}
            {%- endif -%}
        {%- endfor -%}
        {%- if not t.get('id') or not t.get('label') -%}
            {{ exceptions.raise_compiler_error("po_core: every module__experiment test needs an id and a label") }}
        {%- endif -%}
        {%- if t.id in seen -%}
            {{ exceptions.raise_compiler_error("po_core: module__experiment test id '" ~ t.id ~ "' is listed twice") }}
        {%- endif -%}
        {%- do seen.append(t.id) -%}
        {%- set measure = t.get('measure', 'gave') -%}
        {%- if measure not in pocore_engine_config__measure_ids() -%}
            {{ exceptions.raise_compiler_error("po_core: module__experiment test '" ~ t.id ~ "': measure '" ~ measure ~ "' is not one of " ~ pocore_engine_config__measure_ids() | join(', ')) }}
        {%- endif -%}
        {%- set window = t.get('window_days', 90) | int -%}
        {%- if window not in pocore_engine_config__kpi_windows(measure) -%}
            {{ exceptions.raise_compiler_error("po_core: module__experiment test '" ~ t.id ~ "': window_days " ~ window ~ " is not one of " ~ pocore_engine_config__kpi_windows(measure) | join(', ') ~ " for " ~ measure) }}
        {%- endif -%}
        {%- set pct = t.get('control_pct') -%}
        {%- if pct is none or (pct | float) <= 0 or (pct | float) >= 100 -%}
            {{ exceptions.raise_compiler_error("po_core: module__experiment test '" ~ t.id ~ "': control_pct must be a number between 0 and 100") }}
        {%- endif -%}
        {%- do out.append({'id': t.id, 'label': t.label, 'measure': measure, 'window_days': window,
                           'control_pct': pct | float, 'segment_id': t.get('segment_id')}) -%}
    {%- endfor -%}
    {{ return(out) }}
{% endmacro %}
