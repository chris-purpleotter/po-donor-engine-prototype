{#
  Every engine band column: {band column: {source, missing (label for no band), bands: [...]}}.
  time_to_first_gift_band is on pocore__cohort__person_acquisition; the others are month-end columns.
  Changing a band changes every client's numbers.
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
        ]},
        'stage_tenure_band': {'source': 'months_since_stage_entered', 'missing': 'Not recorded', 'bands': [
            {'label': 'Entered this month', 'max': 1},
            {'label': '1 - 2 months', 'min': 1, 'max': 3},
            {'label': '3 - 5 months', 'min': 3, 'max': 6},
            {'label': '6 - 11 months', 'min': 6, 'max': 12},
            {'label': '1 - 2 years', 'min': 12, 'max': 24},
            {'label': '2 years+', 'min': 24}
        ]},
        'time_to_first_gift_band': {'source': 'days_to_first_gift', 'missing': 'No sign-up date', 'bands': [
            {'label': 'Gift before sign-up', 'max': 0},
            {'label': 'Same day', 'min': 0, 'max': 1},
            {'label': '1 - 30 days', 'min': 1, 'max': 31},
            {'label': '31 - 90 days', 'min': 31, 'max': 91},
            {'label': '91 - 365 days', 'min': 91, 'max': 366},
            {'label': '1 - 2 years', 'min': 366, 'max': 731},
            {'label': '2 years+', 'min': 731}
        ]}
    } -%}
    {{ return(out) }}
{% endmacro %}
