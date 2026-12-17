{#
  The client's own columns: every column of their people or gifts model that isn't a contract column.
  The engine copies them unchanged onto pocore__entity__person and pocore__event__gift.
  Read from the warehouse at run time (empty at parse), like dbt_utils.star.
  client_columns stops the build if a client column reuses an engine column name.
#}

{% macro pocore_client_config__contract_columns(input) %}
    {%- set contract = {
        'people': ['person_id', 'created_at', 'region', 'acquisition_channel', 'acquisition_channel_group', 'acquisition_theme', 'person_type',
                   'household_id', 'is_deceased', 'source_system', 'source_record_id'],
        'gifts': ['gift_id', 'person_id', 'gift_date', 'amount', 'gift_type', 'recurring_schedule_id', 'is_refund',
                  'gift_category', 'is_kpi_eligible', 'exclusion_reason', 'source_system', 'source_record_id'],
    } -%}
    {{ return(contract[input]) }}
{% endmacro %}

{% macro pocore_client_config__input_columns(input) %}
    {%- if not execute -%}{{ return([]) }}{%- endif -%}
    {%- set names = [] -%}
    {%- for column in adapter.get_columns_in_relation(pocore_client_config__input_model(input)) -%}
        {%- do names.append(column.name | lower) -%}
    {%- endfor -%}
    {{ return(names) }}
{% endmacro %}

{% macro pocore_client_config__client_columns(input, engine_columns) %}
    {%- set contract = pocore_client_config__contract_columns(input) -%}
    {%- set engine = engine_columns | map('lower') | list -%}
    {%- set out = [] -%}
    {%- for name in pocore_client_config__input_columns(input) if name not in contract -%}
        {%- if name in engine -%}
            {{ exceptions.raise_compiler_error("po_core: the client's " ~ input ~ " model has a column '" ~ name ~ "', which is also an engine column: rename it in the conform model.") }}
        {%- endif -%}
        {%- do out.append(name) -%}
    {%- endfor -%}
    {{ return(out) }}
{% endmacro %}
