{{ config(enabled=var('touches_model', none) is not none) }}
-- Contract gate for touches (optional): every contact with a person, from any source. One row per touch.
--   touch_id          unique
--   person_id         from identity, as with gifts
--   touch_date        the day it happened (an email's send date, a mailing's drop date, the day they signed)
--   touch_channel     one of pocore_engine_config__touch_channels() (lower case; conform maps the source's words)
--   direction         'outbound' (we contacted them) or 'inbound' (they did something: signed, attended, called)
--   campaign          optional: appeal, message or event name
--   source_system, source_record_id   lineage
-- Only touches that happened: conform drops bounces, failed sends and no-shows. Email opens are not touches.
{%- if var('touches_model', none) is not none %}
select
    cast(touch_id as {{ dbt.type_string() }})          as touch_id,
    cast(person_id as {{ dbt.type_string() }})         as person_id,
    cast(touch_date as date)                           as touch_date,
    cast(lower(touch_channel) as {{ dbt.type_string() }}) as touch_channel,
    cast(lower(direction) as {{ dbt.type_string() }})  as direction,
    cast(campaign as {{ dbt.type_string() }})          as campaign,
    cast(source_system as {{ dbt.type_string() }})     as source_system,
    cast(source_record_id as {{ dbt.type_string() }})  as source_record_id
from {{ pocore_client_config__input_model("touches") }}
{%- else %}
-- disabled: no touches_model (models are parsed even when disabled, so the ref above must not run)
select 1 as placeholder
{%- endif %}
