{{ config(enabled=var('touches_model', none) is not none) }}
{#
  One row per touch dated by as_of. Touches whose person isn't in pocore_base__person are dropped
  (the input only warns). Sequence labels are on pocore_base__activity.
#}
{%- if var('touches_model', none) is not none %}

with

pocore_input__touches as (select * from {{ ref('pocore_input__touches') }}),

pocore_base__person as (select * from {{ ref('pocore_base__person') }})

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
inner join pocore_base__person
    on pocore_base__person.person_id = pocore_input__touches.person_id
where pocore_input__touches.touch_date <= {{ pocore_client_config__as_of_date() }}

{%- else %}
select 1 as placeholder
{%- endif %}
