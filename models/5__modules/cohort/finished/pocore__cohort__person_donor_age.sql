{#- Always built: the cohort module has no switch. -#}
{#
  One row per donor x age (months since first gift, from module__cohort.value_horizons_months). Every donor gets
  every age, observed or not, so a cohort's size is the same at every age.
#}

{%- set horizons = pocore_client_config__module('cohort').value_horizons_months -%}
{%- if horizons | length == 0 or horizons != horizons | sort or horizons[0] < 1 -%}
    {{ exceptions.raise_compiler_error("po_core: module__cohort.value_horizons_months must be whole months in increasing order, the first at least 1 (e.g. [3, 6, 12, 24, 36]); got " ~ horizons) }}
{%- endif -%}
{%- set float = dbt.type_float() -%}
{%- set cap_percentile = 95 -%}

with

pocore__event__gift as (select * from {{ ref('pocore__event__gift') }}),

pocore__cohort__person_acquisition as (select * from {{ ref('pocore__cohort__person_acquisition') }}),

donors as (

    select
        person_id,
        first_gift_date,
        acquisition_year                                                    as cohort_year
    from pocore__cohort__person_acquisition

),

-- Refunds are included as negative amounts, dated by the refund.
eligible_gifts as (

    select
        pocore__event__gift.person_id,
        pocore__event__gift.gift_date,
        pocore__event__gift.amount,
        pocore__event__gift.is_qualifying,
        pocore__event__gift.is_first_gift
    from pocore__event__gift
    inner join donors
        on donors.person_id = pocore__event__gift.person_id
    where pocore__event__gift.is_kpi_eligible

),

horizons as (

    {%- for horizon in horizons %}
    select cast({{ horizon }} as {{ dbt.type_int() }}) as age_months
    {%- if not loop.last %}
    union all
    {%- endif %}
    {%- endfor %}

),

-- Window is [first_gift_date, window_end).
person_ages as (

    select
        donors.*,
        horizons.age_months,
        cast({{ dbt.dateadd('month', 'horizons.age_months', 'donors.first_gift_date') }} as date) as window_end
    from donors
    cross join horizons

),

-- The first gift counts in given_to_date but not in later_qualifying_gifts. Routine recurring payments
-- are not is_qualifying, so they don't make gave_again.
window_totals as (

    select
        person_ages.person_id,
        person_ages.age_months,
        sum(eligible_gifts.amount)                                                           as given_to_date,
        count(case when eligible_gifts.is_qualifying and not eligible_gifts.is_first_gift then 1 end) as later_qualifying_gifts
    from person_ages
    left join eligible_gifts
        on  eligible_gifts.person_id  = person_ages.person_id
        and eligible_gifts.gift_date >= person_ages.first_gift_date
        and eligible_gifts.gift_date <  person_ages.window_end
    group by person_ages.person_id, person_ages.age_months

),

donor_ages as (

select
    person_ages.person_id,
    person_ages.first_gift_date,
    person_ages.cohort_year,
    person_ages.age_months,
    person_ages.window_end,
    coalesce(window_totals.given_to_date, 0)                                                    as given_to_date,
    coalesce(window_totals.later_qualifying_gifts, 0) > 0                                       as gave_again,
    -- observed = the window's last day (window_end - 1) is on or before as_of
    person_ages.window_end
        <= cast({{ dbt.dateadd('day', 1, pocore_client_config__as_of_date()) }} as date)       as is_observed
from person_ages
left join window_totals
    on  window_totals.person_id  = person_ages.person_id
    and window_totals.age_months = person_ages.age_months

),

-- Cap = 95th percentile of given_to_date per cohort_year x age, over the whole cohort (not per channel),
-- from observed donors who gave more than $0.
observed_values_ranked as (

    select
        cohort_year,
        age_months,
        given_to_date,
        row_number() over (partition by cohort_year, age_months order by given_to_date) as value_rank,
        count(*) over (partition by cohort_year, age_months)                            as donors_above_zero
    from donor_ages
    where is_observed and given_to_date > 0

),

caps as (

    select
        cohort_year,
        age_months,
        -- nearest rank: smallest value with value_rank / donors_above_zero >= 0.95, in integers to avoid float rounding
        min(case when value_rank * 100 >= {{ cap_percentile }} * donors_above_zero then given_to_date end) as cap_amount
    from observed_values_ranked
    group by cohort_year, age_months

),

capped as (

select
    donor_ages.*,
    caps.cap_amount,
    case when caps.cap_amount is not null and donor_ages.given_to_date > caps.cap_amount
         then caps.cap_amount else donor_ages.given_to_date end                    as capped_given_to_date
from donor_ages
left join caps
    on  caps.cohort_year = donor_ages.cohort_year
    and caps.age_months  = donor_ages.age_months

)

-- The whole cohort's capped value per observed donor, on every row: the benchmark for the value index
-- (a group's capped value per donor / this, the same donors on both sides).
select
    capped.*,
    avg(case when capped.is_observed then cast(capped.capped_given_to_date as {{ float }}) end) over (
        partition by capped.cohort_year, capped.age_months)                                   as cohort_capped_value_per_donor
from capped
