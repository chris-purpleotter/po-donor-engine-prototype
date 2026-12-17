-- Contract gate for people, prospects included. household_id is optional: blank, null or missing -> person_id.
{%- set people_model = pocore_client_config__input_model("people") %}
{%- set has_household = execute and 'household_id' in (adapter.get_columns_in_relation(people_model) | map(attribute='name') | map('lower') | list) %}
select
    cast(person_id as {{ dbt.type_string() }}) as person_id,
    cast(created_at as date) as created_at,
    cast(region as {{ dbt.type_string() }}) as region,
    cast(acquisition_channel as {{ dbt.type_string() }}) as acquisition_channel,
    cast(acquisition_channel_group as {{ dbt.type_string() }}) as acquisition_channel_group,
    cast(acquisition_theme as {{ dbt.type_string() }}) as acquisition_theme,
    cast(person_type as {{ dbt.type_string() }}) as person_type,
    cast({% if has_household %}coalesce(nullif(trim(cast(household_id as {{ dbt.type_string() }})), ''), cast(person_id as {{ dbt.type_string() }})){% else %}person_id{% endif %} as {{ dbt.type_string() }}) as household_id,
    cast(is_deceased as boolean) as is_deceased,
    cast(source_system as {{ dbt.type_string() }}) as source_system,
    cast(source_record_id as {{ dbt.type_string() }}) as source_record_id
from {{ pocore_client_config__input_model("people") }}
