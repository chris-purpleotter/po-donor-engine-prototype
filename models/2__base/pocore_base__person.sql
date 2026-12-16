{#
  pocore_base__person — ONE ROW PER PERSON: everyone in the `people` contract, with or without
  gifts. ENTITY layer: one row per thing that exists, with its attributes as they are now
  (contract columns and lineage). The client's own columns are added after this, on pocore__entity__person
  (pocore_client_config__client_columns). Everything downstream
  reads people from here, never from pocore_input__*.

  DATA THROUGH: a person enters the engine once they exist by as_of: created on or before it, or with
  a gift on or before it (so every gift the engine sees has its person).

  The slot for engine-standard person attributes: if the engine ever derives one for every
  client (an age band from a birth date, a standard region), it is computed here.
    is_segment_population   everyone who isn't deceased, organisations included: who a client's own segments
                            start from (SPEC §6.7).
    is_standard_segment_population
                            the individuals in it: who the standard segments on
                            pocore__snapshot__person_month_end start from (they are individual-donor playbooks).
#}

with

pocore_input__people as (select * from {{ ref('pocore_input__people') }})

select
    pocore_input__people.person_id,
    pocore_input__people.created_at,
    pocore_input__people.person_type,
    pocore_input__people.household_id,
    pocore_input__people.is_deceased,
    pocore_input__people.region,
    pocore_input__people.acquisition_channel,
    pocore_input__people.acquisition_theme,
    pocore_input__people.source_system,
    pocore_input__people.source_record_id,
    not pocore_input__people.is_deceased                                                          as is_segment_population,
    not pocore_input__people.is_deceased
        and pocore_input__people.person_type = 'individual'                                       as is_standard_segment_population
from pocore_input__people
where pocore_input__people.created_at <= {{ pocore_client_config__as_of_date() }}
   or pocore_input__people.person_id in (
        select person_id from {{ ref('pocore_input__gifts') }} where gift_date <= {{ pocore_client_config__as_of_date() }}
   )
