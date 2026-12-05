{{ config(enabled=var('experiment_assignments_model', none) is not none) }}
-- Contract gate for test assignments (v0.18.0, optional): who got the test treatment and who was the control in
-- each test the client ran. The engine never decides who goes where (DESIGN §9.6): this comes from
-- whatever tool made the list. One row per test x person.
--   experiment_id   matches an id in module__experiment.tests
--   arm             'test' or 'control' (lower case; conform maps the tool's own words)
--   assigned_date   the day the list was drawn: results count gifts AFTER this day
{%- if var('experiment_assignments_model', none) is not none %}
select
    cast(experiment_id as {{ dbt.type_string() }})   as experiment_id,
    cast(person_id as {{ dbt.type_string() }})       as person_id,
    cast(lower(arm) as {{ dbt.type_string() }})      as arm,
    cast(assigned_date as date)                      as assigned_date
from {{ pocore_client_config__input_model("experiment_assignments") }}
{%- else %}
-- disabled: no experiment_assignments_model (models are parsed even when disabled, so the ref above must not run)
select 1 as placeholder
{%- endif %}
