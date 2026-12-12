-- Foundation tables agree with each other and with the input (DESIGN §6.2). Zero rows = pass.
--   1. pocore_foundation__gift ties exactly to the gifts input up to as_of (data through: every gift once)
--   2. pocore_foundation__group people_in_group = membership rows at the latest month-end
--   3. capped revenue is never above uncapped revenue on the month-end table
-- Totals the report shows are checked through the saved queries (scripts/check_saved_queries.py).

with gift_check as (
    select 1 as problem
    from (select count(*) as n, sum(amount) as amt from {{ ref('pocore_foundation__gift') }}) as foundation_gifts
    cross join (select count(*) as n, sum(amount) as amt from {{ ref('pocore_input__gifts') }}
                where gift_date <= date '2026-09-30') as input_gifts
    where foundation_gifts.n != input_gifts.n or abs(foundation_gifts.amt - input_gifts.amt) > 0.001
),

group_check as (
    select pocore_foundation__group.group_id
    from {{ ref('pocore_foundation__group') }} as pocore_foundation__group
    left join (
        select group_id, count(*) as n
        from {{ ref('pocore_foundation__person__group__month_end') }}
        where month_end_date = (select max(month_end_date) from {{ ref('pocore_foundation__person__group__month_end') }})
        group by group_id
    ) as members_now on members_now.group_id = pocore_foundation__group.group_id
    where coalesce(members_now.n, 0) != pocore_foundation__group.people_in_group
),

cap_check as (
    select person_id
    from {{ ref('pocore_foundation__person__month_end') }}
    where revenue_uncapped_365d < revenue_365d - 0.001
       or revenue_uncapped_90d  < revenue_90d  - 0.001
)

select 'foundation gift vs input' as check_name, cast(null as {{ dbt.type_string() }}) as detail from gift_check
union all select 'group size vs membership', group_id from group_check
union all select 'uncapped < capped revenue', cast(person_id as {{ dbt.type_string() }}) from cap_check
