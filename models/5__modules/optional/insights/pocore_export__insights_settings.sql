{{ config(enabled=pocore_client_config__module_enabled('insights')) }}

{#
  pocore_export__insights_settings — ONE ROW PER SETTING (key, value) for Supporter Insights:
  the client's insights var (with defaults), plus revenue_cap, the engine version, as_of, the fiscal
  year start and the test-planning z, so the report tool reads everything from the warehouse and
  needs no config of its own. Every value is stored as text.
#}

{%- set insights_settings = pocore_client_config__insights_settings() -%}
{#- the test-planning z (the same as pocore_group__power), so the test size in the report's
    "Try a different group" (Test planning tab) uses the client's alpha and power instead of a
    hardcoded default. test_z = z for alpha (two-sided) + z for power. -#}
{%- set group_settings = pocore_client_config__module('group') -%}
{%- set test_z = pocore_helpers__z(1 - (group_settings.alpha | float) / 2) + pocore_helpers__z(group_settings.power | float) -%}
{%- set rows = [
    ('client_name', insights_settings.client_name),
    ('window_days', insights_settings.window_days),
    ('holdout_pct', insights_settings.holdout_pct),
    ('min_group_size', insights_settings.min_group_size),
    ('revenue_cap', var('revenue_cap')),
    ('engine_version', pocore_engine_config__version()),
    ('as_of', pocore_client_config__as_of_text()),
    ('fiscal_year_start_month', var('fiscal_year_start_month')),
    ('test_z', '%.6f' | format(test_z)),
] -%}

{% for setting_name, setting_value in rows %}
select
    '{{ setting_name }}'                                            as setting,
    cast({{ pocore_helpers__string_literal(setting_value | string) }} as {{ dbt.type_string() }}) as value
{% if not loop.last %}union all{% endif %}
{% endfor %}
