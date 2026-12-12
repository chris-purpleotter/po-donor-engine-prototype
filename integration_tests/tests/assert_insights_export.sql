{{ config(enabled=po_core.pocore_client_config__module_enabled('insights')) }}

-- Supporter Insights export (as_of = 2026-09-30, insights var in dbt_project.yml). Zero rows = pass.
-- Population now (individuals, not deceased): D01-D07, D10 = 8 people.
--   Stage: lapsed 4 (D01, D04, D06, D10), deep_lapsed 1 (D02), active 1 (D03), sustainer 1 (D05), prospect 1 (D07)
--   (the cube holds the stage LABELS: lifecycle_stage gets the engine's labels as bands, v0.3.6)
--   Lifetime giving (engine band, v0.19.0): $0 = D06, D07; $1 - $99 = D02 25, D04 40, D05 60;
--   $100 - $249 = D01 125; $250 - $999 = D03 250, D10 250
--   Recruitment cost (client band, written in conform_people): Under $20 = D01 (10); $20+ = D05 (30); Not recorded 6
-- The 'now' cube rows must add up to exactly that, and each combination appears once per period.

with cube as (
    select * from {{ ref('pocore_export__insights_cube') }}
),

expected as (
    select 'stage' as kind, 'Lapsed (13-24 months)' as value, 4 as people union all
    select 'stage', 'Deep lapsed (24+ months)', 1 union all
    select 'stage', 'Active (gave in last 12 months)', 1 union all
    select 'stage', 'Sustainers (active monthly)', 1 union all
    select 'stage', 'Prospects (no gifts yet)', 1 union all
    select 'band', '$0', 2 union all
    select 'band', '$1 - $99', 3 union all
    select 'band', '$100 - $249', 1 union all
    select 'band', '$250 - $999', 2 union all
    select 'cost', 'Under $20', 1 union all
    select 'cost', '$20+', 1 union all
    select 'cost', 'Not recorded', 6 union all
    select 'total', 'all', 8
),

actual as (
    select 'stage' as kind, lifecycle_stage as value, sum(people) as people from cube where period = 'now' group by lifecycle_stage
    union all
    select 'band', lifetime_giving_band, sum(people) from cube where period = 'now' group by lifetime_giving_band
    union all
    select 'cost', acquisition_cost_band, sum(people) from cube where period = 'now' group by acquisition_cost_band
    union all
    select 'total', 'all', sum(people) from cube where period = 'now'
),

counts as (
    select e.kind, e.value, 'now counts' as problem
    from expected as e
    left join actual as a on a.kind = e.kind and a.value = e.value
    where a.people is distinct from e.people
),

dupes as (
    select period as kind, lifecycle_stage as value, 'duplicate combination' as problem
    from cube
    group by period, lifecycle_stage, is_board_member, lifetime_giving_band, acquisition_cost_band
    having count(*) > 1
),

settings as (
    select setting as kind, value, 'setting' as problem
    from {{ ref('pocore_export__insights_settings') }}
    where (setting = 'window_days' and value <> '90')
       or (setting = 'client_name' and value <> 'Integration test (who''s tested)')
       or (setting = 'as_of' and value <> '2026-09-30')
       or (setting = 'revenue_cap' and value <> '1000')
),

dims as (
    select 'dimensions' as kind, cast(count(*) as {{ dbt.type_string() }}) as value,
           'expected 14 rows (6 stages + 6 lifetime bands ending Not recorded + 2 client columns, one row each: the report lists their values)' as problem
    from {{ ref('pocore_export__insights_dimensions') }}
    having count(*) <> 14
)

select * from counts
union all select * from dupes
union all select * from settings
union all select * from dims
