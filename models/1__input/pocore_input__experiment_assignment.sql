{{ config(enabled=var('experiment_assignments_model', none) is not none) }}
-- One row per test x person: who was in the test arm and who was control. The client's tool draws the list; the engine never assigns.
{%- if var('experiment_assignments_model', none) is not none %}
select
    cast(experiment_id as {{ dbt.type_string() }})   as experiment_id,
    cast(person_id as {{ dbt.type_string() }})       as person_id,
    cast(lower(arm) as {{ dbt.type_string() }})      as arm,
    cast(assigned_date as date)                      as assigned_date
from {{ pocore_client_config__input_model("experiment_assignments") }}
{%- else %}
-- disabled models are still parsed, so the ref above must not render
select 1 as placeholder
{%- endif %}
