{#
  Band columns (v0.19.0): every <column>_band the engine builds, with its bands in order. The ONE list,
  so the report's checkboxes, group rules and the columns themselves agree.

    first_gift_band        engine-owned, from first_gift_amount (person x month-end)
    lifetime_giving_band   engine-owned, from net_giving_lifetime (person x month-end)
    acquisition_channel_band   the client's var acquisition_channel_bands (values of acquisition_channel);
                           without it the column is a copy of acquisition_channel and has no fixed list
    attr_<name>_band       the client's people_extra_columns bands

  Returns {band column: {'source': column it is built from, 'bands': [...] or none, 'missing': label for values
  in no band}}.
  Changing an engine-owned band changes numbers for every client: MAJOR (D12).
#}
{% macro pocore_engine_config__bands() %}
    {%- set out = {
        'first_gift_band': {'source': 'first_gift_amount', 'missing': 'No gift yet', 'bands': [
            {'label': 'Under $25', 'max': 25},
            {'label': '$25 - $99', 'min': 25, 'max': 100},
            {'label': '$100 - $249', 'min': 100, 'max': 250},
            {'label': '$250 - $999', 'min': 250, 'max': 1000},
            {'label': '$1,000+', 'min': 1000}
        ]},
        'lifetime_giving_band': {'source': 'net_giving_lifetime', 'missing': 'Not recorded', 'bands': [
            {'label': '$0', 'max': 1},
            {'label': '$1 - $99', 'min': 1, 'max': 100},
            {'label': '$100 - $249', 'min': 100, 'max': 250},
            {'label': '$250 - $999', 'min': 250, 'max': 1000},
            {'label': '$1,000+', 'min': 1000}
        ]}
    } -%}
    {%- set channel = var('acquisition_channel_bands', []) or [] -%}
    {%- do out.update({'acquisition_channel_band': {'source': 'acquisition_channel', 'missing': 'Not recorded',
            'bands': pocore_helpers__check_bands('acquisition_channel_bands', channel) if channel | length > 0 else none}}) -%}
    {%- for c in pocore_client_config__people_extra_columns() -%}
        {%- if c.bands -%}
            {%- do out.update({'attr_' ~ c.name ~ '_band': {'source': 'attr_' ~ c.name, 'bands': c.bands, 'missing': 'Not recorded'}}) -%}
        {%- endif -%}
    {%- endfor -%}
    {{ return(out) }}
{% endmacro %}
