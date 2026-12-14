{#
  The client's own columns (step 4 / 1c of DESIGN_foundation_semantic.md): every column of their people or gifts
  model that isn't a contract column. Nothing to configure: a client adds a column in their conform SQL and segment
  rules (people), custom rollups' `where` (gifts) and the report's dimensions can name it. The engine copies these
  columns, unchanged, onto pocore__person (people) and pocore__gift (gifts), and nowhere else. MetricFlow sees one
  only when the client adds a `dimension:` line for it in their foundation__person.yml / foundation__gift.yml.

  Read from the warehouse when the model runs (dbt parses with none), like dbt_utils.star.

    pocore_client_config__input_columns('people')                    -> every column name, lowercase
    pocore_client_config__client_columns('people', engine_columns)   -> the client's own columns; stops the build
                                                                        when one reuses an engine column name
                                                                        (a segment rule would be ambiguous)
#}

{% macro pocore_client_config__contract_columns(input) %}
    {%- set contract = {
        'people': ['person_id', 'created_at', 'region', 'acquisition_channel', 'acquisition_theme', 'person_type',
                   'is_deceased', 'source_system', 'source_record_id', 'acquisition_cost'],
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
            {{ exceptions.raise_compiler_error("po_core: the client's " ~ input ~ " model has a column '" ~ name ~ "', which is also an engine column: rename it in the conform model (a segment rule or rollup naming it would be ambiguous).") }}
        {%- endif -%}
        {%- do out.append(name) -%}
    {%- endfor -%}
    {{ return(out) }}
{% endmacro %}
