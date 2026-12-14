{#
  Band columns (v0.19.0): every <column>_band the engine builds, with its bands in order. The ONE list,
  so the report's checkboxes, segment rules and the columns themselves agree.

    first_gift_band        engine-owned, from first_gift_amount (person x month-end)
    lifetime_giving_band   engine-owned, from net_giving_lifetime (person x month-end)
  The client's own bands are columns of their conform people model (a case expression), not engine bands
  (step 4); a report dimension on one lists its values alphabetically.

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
    {{ return(out) }}
{% endmacro %}
