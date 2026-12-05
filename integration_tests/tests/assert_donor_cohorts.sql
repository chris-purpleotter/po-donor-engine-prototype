{{ config(enabled=po_core.pocore_client_config__module_enabled('movement')) }}
-- Hand-calculated cohorts (calendar years; as_of = 2026-09-30). Zero rows = pass.
-- 2023 cohort = {D01, D02} (size 2): 2023 total 2 (both New); 2024 total 1 (D01 Second year);
--   2025 total 0; 2026 total 0.
-- 2024 cohort = {D03} (size 1): 2024 New; 2025 Second year; 2026 none.
-- 2025 cohort = {D04, D06, D10} (size 3; D06's gift was later refunded but the gift still counts).
-- 2026 cohort = {D05}, whose first gift was a monthly payment.
-- cohort_type 'first_one_time' (v0.15.0) leaves out people whose first gift was recurring: the 2023-2025
-- cohorts are all one-time starters, so they match 'first_gift'; D05 is left out, so the one-time track
-- has NO 2026 cohort.

with expected as (
    {%- for cohort_type in ['first_gift', 'first_one_time'] %}
    select '{{ cohort_type }}' as cohort_type, 2023 as cohort_year, 2023 as fiscal_year, 2 as cohort_size, 2 as total_donors, 2 as new_donors, 0 as second_year_donors union all
    select '{{ cohort_type }}', 2023, 2024, 2, 1, 0, 1 union all
    select '{{ cohort_type }}', 2023, 2025, 2, 0, 0, 0 union all
    select '{{ cohort_type }}', 2023, 2026, 2, 0, 0, 0 union all
    select '{{ cohort_type }}', 2024, 2024, 1, 1, 1, 0 union all
    select '{{ cohort_type }}', 2024, 2025, 1, 1, 0, 1 union all
    select '{{ cohort_type }}', 2024, 2026, 1, 0, 0, 0 union all
    select '{{ cohort_type }}', 2025, 2025, 3, 3, 3, 0 union all
    {%- endfor %}
    select 'first_gift', 2026, 2026, 1, 1, 1, 0
),

checks as (

    select e.*, a.total_donors as a_total, a.new_donors as a_new, a.second_year_donors as a_second, a.cohort_size as a_size
    from expected as e
    left join {{ ref('pocore__cohort__year') }} as a
        on a.cohort_type = e.cohort_type and a.cohort_year = e.cohort_year and a.fiscal_year = e.fiscal_year
    where a.cohort_year is null
       or a.cohort_size        != e.cohort_size
       or a.total_donors       != e.total_donors
       or a.new_donors         != e.new_donors
       or a.second_year_donors != e.second_year_donors

),

-- the monthly starter's cohort must not exist on the one-time track
monthly_starter_leak as (

    select cohort_type, cohort_year, fiscal_year, cohort_size, total_donors, new_donors, second_year_donors,
           total_donors as a_total, new_donors as a_new, second_year_donors as a_second, cohort_size as a_size
    from {{ ref('pocore__cohort__year') }}
    where cohort_type = 'first_one_time' and cohort_year = 2026

)

select * from checks
union all
select * from monthly_starter_leak
