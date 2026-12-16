-- Contract gate for donors (SPEC §6.1).
-- Includes zero-gift contacts (prospects). Same pattern as pocore_input__gifts:
-- explicit columns, exact types, upstream resolved by pocore_client_config__input_model('people').
-- household_id is optional: the client's column when their people model has one (blank -> person_id), else
-- person_id, so every person has a household (on their own when the client has no households).
{%- set people_model = pocore_client_config__input_model("people") %}
{%- set has_household = execute and 'household_id' in (adapter.get_columns_in_relation(people_model) | map(attribute='name') | map('lower') | list) %}
select
    cast(person_id as {{ dbt.type_string() }}) as person_id,
    cast(created_at as date) as created_at,
    cast(region as {{ dbt.type_string() }}) as region,
    cast(acquisition_channel as {{ dbt.type_string() }}) as acquisition_channel,
    cast(acquisition_theme as {{ dbt.type_string() }}) as acquisition_theme,
    cast(person_type as {{ dbt.type_string() }}) as person_type,
    cast({% if has_household %}coalesce(cast(household_id as {{ dbt.type_string() }}), cast(person_id as {{ dbt.type_string() }})){% else %}person_id{% endif %} as {{ dbt.type_string() }}) as household_id,
    cast(is_deceased as boolean) as is_deceased,
    -- lineage (v0.4.0): where this person record came from, e.g. 'salesforce' /
    -- '0035e00000AbCdE'
    cast(source_system as {{ dbt.type_string() }}) as source_system,
    cast(source_record_id as {{ dbt.type_string() }}) as source_record_id
from {{ pocore_client_config__input_model("people") }}
