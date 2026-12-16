-- Foundation tables agree with each other and with the input (DESIGN §6.2). Zero rows = pass.
--   1. pocore__event__gift ties exactly to the gifts input up to as_of (data through: every gift once)
--   2. capped revenue is never above uncapped revenue on the month-end table (the cap also floors at 0, so a
--      window holding only a refund, D09's G019, is capped at 0 while uncapped is negative)
-- Totals the report shows are checked through the saved queries (scripts/check_saved_queries.py).

with gift_check as (
    select 1 as problem
    from (select count(*) as n, sum(amount) as amt from {{ ref('pocore__event__gift') }}) as foundation_gifts
    cross join (select count(*) as n, sum(amount) as amt from {{ ref('pocore_input__gifts') }}
                where gift_date <= date '2026-09-30') as input_gifts
    where foundation_gifts.n != input_gifts.n or abs(foundation_gifts.amt - input_gifts.amt) > 0.001
),

cap_check as (
    select person_id
    from {{ ref('pocore__snapshot__person_month_end') }}
    where case when revenue_uncapped_365d < 0 then 0 else revenue_uncapped_365d end < revenue_365d - 0.001
       or case when revenue_uncapped_90d  < 0 then 0 else revenue_uncapped_90d  end < revenue_90d  - 0.001
)

select 'foundation gift vs input' as check_name, cast(null as {{ dbt.type_string() }}) as detail from gift_check
union all select 'uncapped < capped revenue', cast(person_id as {{ dbt.type_string() }}) from cap_check
