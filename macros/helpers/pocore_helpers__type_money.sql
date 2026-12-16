{#
  The money type. Plain numeric has a different default scale per warehouse (Snowflake 38,0 drops cents),
  and BigQuery rejects numeric(18,2) in CAST but its numeric keeps 9 decimals.
  models/1__input/_schema.yml repeats this in the contract's data_type.
#}

{% macro pocore_helpers__type_money() %}
    {{ return(adapter.dispatch('pocore_helpers__type_money', 'po_core')()) }}
{% endmacro %}

{% macro default__pocore_helpers__type_money() %}
    {{ return('numeric(18,2)') }}
{% endmacro %}

{% macro bigquery__pocore_helpers__type_money() %}
    {{ return('numeric') }}
{% endmacro %}
