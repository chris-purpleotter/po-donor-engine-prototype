{#
  pocore_entity__person — ONE ROW PER PERSON: everyone in the `people` contract, with or without
  gifts. ENTITY layer: one row per thing that exists, with its attributes as they are now
  (contract columns and lineage).  The client's own columns stay on their people model
  (pocore_client_config__client_columns), never copied here. Everything downstream
  reads people from here, never from pocore_input__*.

  DATA THROUGH: a person enters the engine once they exist by as_of: created on or before it, or with
  a gift on or before it (so every gift the engine sees has its person).

  The slot for engine-standard person attributes: if the engine ever derives one for every
  client (an age band from a birth date, a standard region), it is computed here.
#}
{#- Migration guard (step 4 of DESIGN_foundation_semantic.md): settings that no longer do anything. -#}
{%- for removed in ['people_extra_columns', 'acquisition_channel_bands'] if var(removed, none) -%}
    {{ exceptions.raise_compiler_error("po_core: var '" ~ removed ~ "' was removed in step 4 (client columns): write the column (and any bands, as a case expression) in your conform people model instead. Segment rules and report dimensions name it directly (no attr_ prefix); give it a `dimension:` line for MetricFlow.") }}
{%- endfor -%}

with

pocore_input__people as (select * from {{ ref('pocore_input__people') }})

select
    pocore_input__people.person_id,
    pocore_input__people.created_at,
    pocore_input__people.person_type,
    pocore_input__people.is_deceased,
    pocore_input__people.region,
    pocore_input__people.acquisition_channel,
    pocore_input__people.acquisition_theme,
    pocore_input__people.acquisition_cost,
    pocore_input__people.source_system,
    pocore_input__people.source_record_id
from pocore_input__people
where pocore_input__people.created_at <= {{ pocore_client_config__as_of_date() }}
   or pocore_input__people.person_id in (
        select person_id from {{ ref('pocore_input__gifts') }} where gift_date <= {{ pocore_client_config__as_of_date() }}
   )
