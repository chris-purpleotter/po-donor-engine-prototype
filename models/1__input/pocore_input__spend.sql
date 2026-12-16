{{ config(enabled=var('spend_model', none) is not none) }}
-- One row per spend line (recruitment spend). channel must use the same values as people.acquisition_channel.
{%- if var('spend_model', none) is not none %}
select
    cast({{ dbt.date_trunc('month', 'month') }} as date) as month,
    cast(channel as {{ dbt.type_string() }})           as channel,
    cast(vendor as {{ dbt.type_string() }})            as vendor,
    cast(amount as {{ pocore_helpers__type_money() }})  as amount
from {{ pocore_client_config__input_model("spend") }}
{%- else %}
-- disabled models are still parsed, so the ref above must not render
select 1 as placeholder
{%- endif %}
