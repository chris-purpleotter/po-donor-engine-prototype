{#- Always built, whatever the module switch says: the switch turns off only the module's summary tables (DESIGN_foundation_semantic.md, step 2: dbt v2 can't build a project whose metrics sit on a switched-off semantic model). -#}

{#
  pocore_foundation__person__donor_age — ONE ROW PER DONOR x AGE (months since their first gift).

    first_gift_date   the donor's first KPI-eligible, non-refund gift (foundation__gift.is_first_gift)
    cohort_year       fiscal year of the first gift
    age_months        one of module__cohort.value_horizons_months (e.g. 3, 6, 12, 24, 36)
    window_end        first_gift_date + age_months: the window is [first_gift_date, window_end)
    given_to_date     net KPI-eligible giving in the window, all gift types (refunds subtract,
                      dated by the refund date). Uncapped.
    cap_amount        the cohort's cap at this age: the 95th percentile of given_to_date over the
                      cohort's observed donors who gave more than $0 (nearest rank). The same for
                      every donor of a cohort_year x age; null until someone has given.
    capped_given_to_date   given_to_date lowered to cap_amount where above it: summed, it gives a
                      cohort value that one very large gift can't swing.
    gave_again        another qualifying gift in the window after the first one: a later one-time
                      gift or a new recurring sign-up. Routine recurring payments don't count.
    is_observed       the whole window has happened (its last day is on or before as_of)

  Every donor gets a row for every age, observed or not, so a cohort's size is the same at every age.
  Individuals only, KPI-eligible gifts only, gifts on or before as_of (as everywhere else).

  Inputs: pocore_foundation__gift (gifts and their flags), pocore_foundation__person (channel, type),
  pocore_foundation__person__acquisition (cost per new donor). The cohort roll-up is
  pocore_cohort__first_gift__age.
#}

{%- set horizons = pocore_client_config__module('cohort').value_horizons_months -%}
{%- if horizons | length == 0 or horizons != horizons | sort or horizons[0] < 1 -%}
    {{ exceptions.raise_compiler_error("po_core: module__cohort.value_horizons_months must be whole months in increasing order, the first at least 1 (e.g. [3, 6, 12, 24, 36]); got " ~ horizons) }}
{%- endif -%}
{#- Cost exists when the client gives a per-person acquisition_cost column or a spend_model.
    Without either, acquisition_cost is a typed null so the output columns never change. -#}
{%- set has_cost = pocore_client_config__has_people_extra('acquisition_cost') or var('spend_model', none) is not none -%}
{%- set float = dbt.type_float() -%}
{#- one big gift shouldn't make a cohort look rich: values above the cohort's 95th percentile are capped -#}
{%- set cap_percentile = 95 -%}

with

pocore_foundation__gift as (select * from {{ ref('pocore_foundation__gift') }}),

pocore_foundation__person as (select * from {{ ref('pocore_foundation__person') }}),

pocore_foundation__person__acquisition as (select * from {{ ref('pocore_foundation__person__acquisition') }}),

-- Individuals only, with their channel and acquisition cost. The cost comes from
-- pocore_foundation__person__acquisition: the client's per-person cost, or else the channel's
-- spend that fiscal year / its new donors that year.
people as (

    select
        pocore_foundation__person.person_id,
        coalesce(pocore_foundation__person.acquisition_channel, 'unknown')  as acquisition_channel,
        {%- if has_cost %}
        pocore_foundation__person__acquisition.acquisition_cost            as acquisition_cost
        {%- else %}
        cast(null as {{ float }})                                           as acquisition_cost
        {%- endif %}
    from pocore_foundation__person
    left join pocore_foundation__person__acquisition
        on pocore_foundation__person__acquisition.person_id = pocore_foundation__person.person_id
    where pocore_foundation__person.person_type = 'individual'

),

-- KPI-eligible gifts (refunds included, as negative amounts) of those individuals, up to as_of.
eligible_gifts as (

    select
        pocore_foundation__gift.person_id,
        pocore_foundation__gift.gift_date,
        pocore_foundation__gift.amount,
        pocore_foundation__gift.is_qualifying,
        pocore_foundation__gift.is_first_gift
    from pocore_foundation__gift
    inner join people
        on people.person_id = pocore_foundation__gift.person_id
    where pocore_foundation__gift.is_kpi_eligible
      and pocore_foundation__gift.gift_date <= {{ pocore_client_config__as_of_date() }}

),

-- One row per donor: the date of their first gift (the cohort they belong to).
first_gifts as (

    select person_id, min(gift_date) as first_gift_date
    from eligible_gifts
    where is_first_gift
    group by person_id

),

-- One row per configured age, e.g. 3, 6, 12, 24, 36 months.
horizons as (

    {%- for horizon in horizons %}
    select cast({{ horizon }} as {{ dbt.type_int() }}) as age_months
    {%- if not loop.last %}
    union all
    {%- endif %}
    {%- endfor %}

),

-- Every donor x every age, with the window's exclusive end date: [first_gift_date, window_end).
person_ages as (

    select
        first_gifts.person_id,
        first_gifts.first_gift_date,
        horizons.age_months,
        cast({{ dbt.dateadd('month', 'horizons.age_months', 'first_gifts.first_gift_date') }} as date) as window_end
    from first_gifts
    cross join horizons

),

-- What each donor did inside each window. The window starts ON the first gift date, so the first
-- gift itself is in given_to_date; it is excluded from later_qualifying_gifts by `not is_first_gift`.
-- Donors with no gifts in a window still get a row later (left join, then coalesce to 0 / false).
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

-- Every donor x age, before the cap.
donor_ages as (

select
    person_ages.person_id,
    person_ages.first_gift_date,
    {{ pocore_helpers__fiscal_year('person_ages.first_gift_date') }}                             as cohort_year,
    person_ages.age_months,
    person_ages.window_end,
    coalesce(window_totals.given_to_date, 0)                                                    as given_to_date,
    coalesce(window_totals.later_qualifying_gifts, 0) > 0                                       as gave_again,
    -- observed = the window's last day (window_end - 1) is on or before as_of,
    -- written as window_end <= as_of + 1 day
    person_ages.window_end
        <= cast({{ dbt.dateadd('day', 1, pocore_client_config__as_of_date()) }} as date)       as is_observed,
    people.acquisition_channel,
    people.acquisition_cost
from person_ages
inner join people
    on people.person_id = person_ages.person_id
left join window_totals
    on  window_totals.person_id  = person_ages.person_id
    and window_totals.age_months = person_ages.age_months

),

-- The cap is per cohort_year x age over the WHOLE cohort (not per channel), from observed donors
-- who gave more than $0. Rank them by given_to_date, smallest first.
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
        -- nearest rank: the smallest value whose rank reaches 95% of donors, i.e.
        -- value_rank / donors_above_zero >= 0.95, written as integers to avoid float rounding
        min(case when value_rank * 100 >= {{ cap_percentile }} * donors_above_zero then given_to_date end) as cap_amount
    from observed_values_ranked
    group by cohort_year, age_months

)

select
    donor_ages.*,
    caps.cap_amount,
    -- values above the cap are lowered to it. No cap (nobody above $0 yet): the value stands;
    -- $0 and net-negative donors are below any cap, so untouched
    case when caps.cap_amount is not null and donor_ages.given_to_date > caps.cap_amount
         then caps.cap_amount else donor_ages.given_to_date end                    as capped_given_to_date
from donor_ages
left join caps
    on  caps.cohort_year = donor_ages.cohort_year
    and caps.age_months  = donor_ages.age_months
