-- gave_every_year_since_first_gift, worked out a second way: true when the person gave this year and there is no
-- year from their first gift to this one in which they didn't give. Returns failing rows.
-- (The fixture has no one-time donor who misses a year and comes back; BigQuery dev has thousands.)

with

pocore__snapshot__person_fiscal_year as (select * from {{ ref('pocore__snapshot__person_fiscal_year') }}),

expected as (

    select
        this_year.person_id,
        this_year.fiscal_year,
        this_year.gave_every_year_since_first_gift,
        this_year.gave and not exists (
            select 1
            from pocore__snapshot__person_fiscal_year as earlier_year
            where earlier_year.person_id = this_year.person_id
              and earlier_year.fiscal_year between this_year.cohort_year and this_year.fiscal_year
              and not earlier_year.gave
        )                                                                       as expected_value
    from pocore__snapshot__person_fiscal_year as this_year

)

select *
from expected
where gave_every_year_since_first_gift <> expected_value
