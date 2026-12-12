{#
  pocore_entity__person — ONE ROW PER PERSON: everyone in the `people` contract, with or without
  gifts. ENTITY layer: one row per thing that exists, with its attributes as they are now
  (contract columns, the client's attr_* columns, lineage), joined once. Everything downstream
  reads people from here, never from pocore_input__*.

  DATA THROUGH: a person enters the engine once they exist by as_of: created on or before it, or with
  a gift on or before it (so every gift the engine sees has its person).

  Band columns are built here, once, so every downstream model reads the same labels:
    acquisition_channel_band   the client's var acquisition_channel_bands; without it, a plain copy
                               of acquisition_channel
    attr_<name>_band           for each people_extra_columns entry that has bands
  (band definitions: pocore_engine_config__bands; SQL: pocore_helpers__band_case)

  The slot for engine-standard person attributes: if the engine ever derives one for every
  client (an age band from a birth date, a standard region), it is computed here.
#}
{%- set bands = pocore_engine_config__bands() -%}
{%- set extra = pocore_client_config__people_extra_columns() -%}  {#- [{name, bands}], checked -#}

with

pocore_input__people as (select * from {{ ref('pocore_input__people') }}),

pocore_input__people_attr as (select * from {{ ref('pocore_input__people_attr') }})

select
    pocore_input__people.person_id,
    pocore_input__people.created_at,
    pocore_input__people.person_type,
    pocore_input__people.is_deceased,
    pocore_input__people.region,
    pocore_input__people.acquisition_channel,
    {%- if bands.acquisition_channel_band.bands %}
    {{ pocore_helpers__band_case('pocore_input__people.acquisition_channel', bands.acquisition_channel_band.bands) }} as acquisition_channel_band,
    {%- else %}
    pocore_input__people.acquisition_channel                     as acquisition_channel_band,
    {%- endif %}
    pocore_input__people.acquisition_theme,
    {%- for c in extra %}
    pocore_input__people_attr.attr_{{ c.name }},
    {%- if c.bands %}
    {{ pocore_helpers__band_case('pocore_input__people_attr.attr_' ~ c.name, c.bands) }} as attr_{{ c.name }}_band,
    {%- endif %}
    {%- endfor %}
    pocore_input__people.source_system,
    pocore_input__people.source_record_id
from pocore_input__people
-- people_attr comes from the same conform model, so every person has a row; left join to be safe
left join
    pocore_input__people_attr
    on pocore_input__people_attr.person_id = pocore_input__people.person_id
where pocore_input__people.created_at <= {{ pocore_client_config__as_of_date() }}
   or pocore_input__people.person_id in (
        select person_id from {{ ref('pocore_input__gifts') }} where gift_date <= {{ pocore_client_config__as_of_date() }}
   )
