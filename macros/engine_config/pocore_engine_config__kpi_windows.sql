{#
  Outcome windows in days: [30, 90, 180, 365], or [90, 180, 365] for retained. Each becomes a column name.
  retained checks for a recurring payment in the window's last recurring_active_days, so that var must be
  shorter than the shortest retained window.
#}

{% macro pocore_engine_config__kpi_windows(kpi=none) %}
    {%- set all_windows = [30, 90, 180, 365] -%}
    {%- set retained_windows = [90, 180, 365] -%}
    {%- if kpi == 'retained' -%}
        {%- if var('recurring_active_days') | int >= retained_windows | min -%}
            {{ exceptions.raise_compiler_error("po_core: recurring_active_days (" ~ var('recurring_active_days') ~ ") must be less than the shortest retained window (" ~ retained_windows | min ~ " days)") }}
        {%- endif -%}
        {{ return(retained_windows) }}
    {%- elif kpi is none or kpi in pocore_engine_config__measure_ids() -%}
        {{ return(all_windows) }}
    {%- else -%}
        {{ exceptions.raise_compiler_error("po_core: pocore_engine_config__kpi_windows called with unknown kpi '" ~ kpi ~ "'") }}
    {%- endif -%}
{% endmacro %}
