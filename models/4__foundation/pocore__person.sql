{#
  pocore__person — ONE ROW PER PERSON: the PERSON DIMENSION of the foundation star.
  Everyone in the `people` contract, with or without gifts.

  Who each person is: contract attributes, as they are NOW
  (current values, D7), plus where the record came from (lineage). No state and no measures:
  "what was true at a month-end" lives on pocore__person__month_end; "what happened
  in a period" on pocore__gift; join on person_id.

  Columns: pocore_entity__person (macro pocore_columns__person), then the client's own columns: every
  non-contract column of their people model, copied with its own name (0.21.0), so their foundation__person
  carries it for SQL and MetricFlow alike. A client column with an engine column's name stops the build.
#}

{%- set engine_columns = adapter.get_columns_in_relation(ref('pocore_entity__person')) | map(attribute='name') | list if execute else [] -%}
{%- set client_columns = pocore_client_config__client_columns('people', engine_columns) if execute else [] %}

with

pocore_entity__person as (select * from {{ ref('pocore_entity__person') }}),

client_people as (select * from {{ pocore_client_config__input_model('people') }})

select
    pocore_entity__person.*
    {%- for column in client_columns %},
    client_people.{{ column }}
    {%- endfor %}
from pocore_entity__person
left join client_people
    on cast(client_people.person_id as {{ dbt.type_string() }}) = pocore_entity__person.person_id
