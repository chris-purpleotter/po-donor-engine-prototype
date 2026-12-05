{{ config(enabled=var('spend_model', none) is not none) }}
-- Contract gate for acquisition spend (v0.13.0, optional): what the client spent recruiting donors.
-- One row per spend line; the realistic minimum is month x channel x amount (a finance ledger by
-- cost centre). vendor is optional (agency invoices, ad platforms). channel must use the SAME values
-- as people.acquisition_channel: cost per new donor divides a channel's spend by the new donors
-- recorded under that channel.
{%- if var('spend_model', none) is not none %}
select
    cast({{ dbt.date_trunc('month', 'month') }} as date) as month,
    cast(channel as {{ dbt.type_string() }})           as channel,
    cast(vendor as {{ dbt.type_string() }})            as vendor,
    cast(amount as {{ pocore_helpers__type_money() }})  as amount
from {{ pocore_client_config__input_model("spend") }}
{%- else %}
-- disabled: no spend_model (models are parsed even when disabled, so the ref above must not run)
select 1 as placeholder
{%- endif %}
