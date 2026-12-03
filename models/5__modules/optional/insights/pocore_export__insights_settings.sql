{{ config(enabled=pocore_client_config__module_enabled('insights')) }}

{#
  pocore_export__insights_settings — ONE ROW PER SETTING (key, value) for Supporter Insights:
  the client's insights var (with defaults), plus the engine version and as_of, so the report tool
  reads everything from the warehouse and needs no config of its own.
#}

{%- set s = pocore_client_config__insights_settings() -%}
{#- the test-planning z (the same as pocore_group__power), so the report's "Build a group" test size
    uses the client's alpha and power instead of a hardcoded default -#}
{%- set g = pocore_client_config__module('group') -%}
{%- set test_z = pocore_helpers__z(1 - (g.alpha | float) / 2) + pocore_helpers__z(g.power | float) -%}
{%- set rows = [
    ('client_name', s.client_name),
    ('window_days', s.window_days),
    ('holdout_pct', s.holdout_pct),
    ('min_group_size', s.min_group_size),
    ('revenue_cap', var('revenue_cap')),
    ('engine_version', pocore_engine_config__version()),
    ('as_of', var('as_of')),
    ('fiscal_year_start_month', var('fiscal_year_start_month')),
    ('test_z', '%.6f' | format(test_z)),
] -%}

{% for k, v in rows %}
select
    '{{ k }}'                                                       as setting,
    cast({{ pocore_helpers__string_literal(v | string) }} as {{ dbt.type_string() }}) as value
{% if not loop.last %}union all{% endif %}
{% endfor %}
