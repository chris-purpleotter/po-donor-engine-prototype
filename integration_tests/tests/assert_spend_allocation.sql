{{ config(enabled=po_core.pocore_client_config__module_enabled('cohort')) }}

-- v0.13.0 spend -> cost per new donor (pocore_cohort__person__acquisition_cost). Zero rows = pass.
-- seeds/raw_spend.csv: Web 2025 $200 + $100 (no vendor), Direct Mail 2023 $80, Face to Face 2026 $500,
-- Event 2022 $100 (no new Event donors that year -> not allocated).
--   D02 DM 2023: 80 / 1 = 80          D04, D06 Web 2025: 300 / 2 = 150 each
--   D01 Web 2023: no Web spend in 2023, own cost 10 -> 10
--   D05 F2F 2026: allocated 500 / 1, but its own cost 30 wins -> 30
--   D03, D09, D10: no spend for their channel-year, no own cost -> null
-- Monthly cost (acquisition_cost_monthly): only where most of the channel-year's new donors started
-- monthly. Web 2025 and DM 2023 started one-time -> null; D05 (own cost) 30; D01 (own cost) 10.

with expected as (
    select 'D01' as person_id, cast(null as double) as allocated, 10.0 as cost, 10.0 as cost_monthly union all
    select 'D02', 80.0,  80.0,  null union all
    select 'D03', null,  null,  null union all
    select 'D04', 150.0, 150.0, null union all
    select 'D05', 500.0, 30.0,  30.0 union all
    select 'D06', 150.0, 150.0, null union all
    select 'D09', null,  null,  null union all
    select 'D10', null,  null,  null
),

actual as (select * from {{ ref('pocore_cohort__person__acquisition_cost') }}),

differs as (
    select coalesce(expected.person_id, actual.person_id) as detail, 'wrong cost' as problem
    from expected
    full outer join actual on actual.person_id = expected.person_id
    where expected.person_id is null or actual.person_id is null
       or (actual.allocated_cost is null) != (expected.allocated is null)
       or abs(coalesce(actual.allocated_cost, 0) - coalesce(expected.allocated, 0)) > 0.001
       or (actual.acquisition_cost is null) != (expected.cost is null)
       or abs(coalesce(actual.acquisition_cost, 0) - coalesce(expected.cost, 0)) > 0.001
       or (actual.acquisition_cost_monthly is null) != (expected.cost_monthly is null)
       or abs(coalesce(actual.acquisition_cost_monthly, 0) - coalesce(expected.cost_monthly, 0)) > 0.001
),

-- every allocated dollar is real spend: per channel-year, allocated = spend (where there were new donors)
allocated as (
    select acquisition_year, acquisition_channel, sum(allocated_cost) as allocated
    from actual group by acquisition_year, acquisition_channel
),

spend as (
    select fiscal_year, channel, sum(amount) as spend
    from {{ ref('pocore_foundation__spend') }} group by fiscal_year, channel
),

unbalanced as (
    select spend.channel as detail, 'allocated cost does not add up to spend' as problem
    from spend
    inner join allocated
        on allocated.acquisition_year = spend.fiscal_year and allocated.acquisition_channel = spend.channel
    where abs(coalesce(allocated.allocated, 0) - spend.spend) > 0.001
),

foundation_rows as (
    select cast(count(*) as {{ dbt.type_string() }}) as detail, 'expected 5 spend rows, one with vendor unspecified' as problem
    from {{ ref('pocore_foundation__spend') }}
    having count(*) != 5 or count(case when vendor = 'unspecified' then 1 end) != 2
)

select * from differs
union all select * from unbalanced
union all select * from foundation_rows
