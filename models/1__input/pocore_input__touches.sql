{{ config(enabled=var('touches_model', none) is not none) }}
-- One row per contact with a person that happened (no bounces, failed sends, no-shows or email opens).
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
-- disabled models are still parsed, so the ref above must not render
select 1 as placeholder
{%- endif %}
