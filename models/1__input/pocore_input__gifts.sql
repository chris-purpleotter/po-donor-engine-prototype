-- Contract gate: casts the client's gifts model to the contract types. A missing column or wrong type fails here.
select
    cast(gift_id as {{ dbt.type_string() }}) as gift_id,
    cast(person_id as {{ dbt.type_string() }}) as person_id,
    cast(gift_date as date) as gift_date,
    cast(amount as {{ pocore_helpers__type_money() }}) as amount,
    cast(gift_type as {{ dbt.type_string() }}) as gift_type,
    cast(recurring_schedule_id as {{ dbt.type_string() }}) as recurring_schedule_id,
    cast(is_refund as boolean) as is_refund,
    cast(gift_category as {{ dbt.type_string() }}) as gift_category,
    cast(is_kpi_eligible as boolean) as is_kpi_eligible,
    cast(exclusion_reason as {{ dbt.type_string() }}) as exclusion_reason,
    cast(source_system as {{ dbt.type_string() }}) as source_system,
    cast(source_record_id as {{ dbt.type_string() }}) as source_record_id
from {{ pocore_client_config__input_model("gifts") }}
