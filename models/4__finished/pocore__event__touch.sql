{{ config(enabled=var('touches_model', none) is not none) }}
{#
  pocore__event__touch — ONE ROW PER TOUCH (optional, touches_model): the touch detail table, finished. Contract columns
  only; the sequence labels are on pocore__event__activity (source_id = touch_id). Built only when touches_model is set
  (SPEC §6.6: no empty table that reads as zero touches).
#}
{%- if var('touches_model', none) is not none %}
select
    touch_id,
    person_id,
    touch_date,
    touch_channel,
    direction,
    campaign,
    source_system,
    source_record_id
from {{ ref('pocore_base__touch') }}
{%- else %}
select 1 as placeholder
{%- endif %}
