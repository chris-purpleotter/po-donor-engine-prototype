{#
  pocore_foundation__person — ONE ROW PER PERSON: the PERSON DIMENSION of the foundation star.
  Everyone in the `people` contract, with or without gifts.

  Who each person is: contract attributes and the client's attr_* columns, as they are NOW
  (current values, D7), plus where the record came from (lineage). No state and no measures:
  "what was true at a month-end" lives on pocore_foundation__person__month_end; "what happened
  in a period" on pocore_foundation__gift; join on person_id.

  A copy of pocore_entity__person (where the columns and bands are built): the foundation exposes
  it under its public name. Columns: macro pocore_columns__person, plus is_after_as_of (created after
  as_of: kept, but the semantic layer's people metric skips them).
#}

with

pocore_entity__person as (select * from {{ ref('pocore_entity__person') }})

select
    pocore_entity__person.*,
    pocore_entity__person.created_at > {{ pocore_client_config__as_of_date() }}  as is_after_as_of
from pocore_entity__person
