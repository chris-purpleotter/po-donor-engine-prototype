{#
  One row per person, gifts or not. A person is in if created by as_of or has a gift by as_of.
  is_segment_population: not deceased (organisations included). is_standard_segment_population: also individual.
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
    pocore_input__people.acquisition_channel_group,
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
