{{ config(enabled=var('touches_model', none) is not none) }}
{#
  Built only when touches_model is set, so a missing table can't read as zero touches.
  Sequence labels are on pocore__event__activity (source_id = touch_id).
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
