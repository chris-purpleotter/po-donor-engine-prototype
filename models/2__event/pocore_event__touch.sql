{{ config(enabled=var('touches_model', none) is not none) }}
{#
  pocore_event__touch — ONE ROW PER TOUCH: the touch detail table (DESIGN_pre_1_0.md §2). Touches dated on or
  before as_of, by people in pocore_entity__person (a touch whose person isn't in people is warned about at the
  input and left out here, so every touch on the spine has a person).
  The sequence labels (number per channel, days since the last gift, next gift) are on the spine,
  pocore_event__activity, where activity_type = touch_channel and source_id = touch_id.
#}
{%- if var('touches_model', none) is not none %}

with

pocore_input__touches as (select * from {{ ref('pocore_input__touches') }}),

pocore_entity__person as (select * from {{ ref('pocore_entity__person') }})

select
    pocore_input__touches.touch_id,
    pocore_input__touches.person_id,
    pocore_input__touches.touch_date,
    pocore_input__touches.touch_channel,
    pocore_input__touches.direction,
    pocore_input__touches.campaign,
    pocore_input__touches.source_system,
    pocore_input__touches.source_record_id
from pocore_input__touches
inner join pocore_entity__person
    on pocore_entity__person.person_id = pocore_input__touches.person_id
where pocore_input__touches.touch_date <= {{ pocore_client_config__as_of_date() }}

{%- else %}
select 1 as placeholder
{%- endif %}
