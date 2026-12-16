{#
  Everyone in the `people` contract, gifts or not, with current attribute values.
  The client's non-contract people columns are appended under their own names; a name clash with an engine column stops the build.
#}

{%- set engine_columns = adapter.get_columns_in_relation(ref('pocore_base__person')) | map(attribute='name') | list if execute else [] -%}
{%- set client_columns = pocore_client_config__client_columns('people', engine_columns) if execute else [] %}

with

pocore_base__person as (select * from {{ ref('pocore_base__person') }}),

client_people as (select * from {{ pocore_client_config__input_model('people') }})

select
    pocore_base__person.*
    {%- for column in client_columns %},
    client_people.{{ column }}
    {%- endfor %}
from pocore_base__person
left join client_people
    on cast(client_people.person_id as {{ dbt.type_string() }}) = pocore_base__person.person_id
