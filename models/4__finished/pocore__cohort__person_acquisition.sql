{#
  pocore__cohort__person_acquisition — ONE ROW PER NEW DONOR (v0.13.0): what it cost to recruit
  them. Every cost number in the cohort tables comes from here. Always built (no module): without
  spend, the cost columns are null.

    first_gift_date          date of the donor's first gift (the semantic model's time)
    acquisition_year         fiscal year of the donor's first gift
    first_gift_band          the engine's first-gift band of that gift (as on the month-end table; never changes)
    first_monthly_month      month of the first recurring payment (= month 1 of pocore__cohort__person_sustainer_month);
    first_monthly_year       and its fiscal year. Null for donors who never gave monthly. Converted donors
                             (started_monthly false) have them too.
    is_paid_acquisition      acquisition_cost above $0
    days_to_first_gift       days from the person's created date (people.created_at) to their first gift: 0 = the
                             same day, negative = the gift came first. Time to first gift (PO Benchmarks).
    time_to_first_gift_band  days_to_first_gift in bands (pocore_engine_config__bands)
    has_gift_history         created on or after the earliest first gift in the data: all their giving since they
                             signed up is in the data. False = they signed up before the gift history starts, so
                             days_to_first_gift may be too long (an earlier gift isn't in the data).
    acquisition_channel      people.acquisition_channel ('unknown' when empty)
    started_monthly          the first gift was a recurring payment
    acquisition_cost         from spend (spend_model): the channel's spend in that fiscal year /
                             the channel's new donors that year. Null without spend for that channel-year.
                             Always this arithmetic (0.24.0 removed the per-person cost: clients rarely know
                             it, and mixing the two over-allocated spend). A vendor paid per sign-up is loaded
                             as spend. Used by every cohort, first-gift and monthly.

  By fiscal year, not month: spend and first payments often fall in different months (sign up in
  March, first payment in April). Spend for a channel-year with no new donors is not allocated
  (see the test assert_spend_allocation). Individuals only, like every cohort.
#}

{%- set has_spend = var('spend_model', none) is not none -%}
{%- set float = dbt.type_float() -%}
{%- set bands = pocore_engine_config__bands() -%}

with

pocore__event__gift as (select * from {{ ref('pocore__event__gift') }}),

pocore__entity__person as (select * from {{ ref('pocore__entity__person') }}),

pocore__cohort__person_sustainer_month as (select * from {{ ref('pocore__cohort__person_sustainer_month') }}),

-- One row per sustainer: their month 1.
sustainer_starts as (

    select person_id, start_month as first_monthly_month, start_year as first_monthly_year
    from pocore__cohort__person_sustainer_month
    where month_number = 1

),

{%- if has_spend %}

pocore__event__spend as (select * from {{ ref('pocore__event__spend') }}),
{%- endif %}

new_donors as (

    select
        pocore__event__gift.person_id,
        pocore__event__gift.gift_date                                         as first_gift_date,
        pocore__event__gift.amount                                            as first_gift_amount,
        {{ pocore_helpers__fiscal_year('pocore__event__gift.gift_date') }}    as acquisition_year,
        coalesce(pocore__entity__person.acquisition_channel, 'unknown')       as acquisition_channel,
        (pocore__event__gift.gift_type = 'recurring')                         as started_monthly,
        {{ dbt.datediff('pocore__entity__person.created_at', 'pocore__event__gift.gift_date', 'day') }} as days_to_first_gift,
        pocore__entity__person.created_at
    from pocore__event__gift
    inner join pocore__entity__person
        on pocore__entity__person.person_id = pocore__event__gift.person_id
    where pocore__event__gift.is_first_gift
      and pocore__entity__person.person_type = 'individual'

),

channel_years as (

    select
        acquisition_year,
        acquisition_channel,
        count(*)                                                       as new_donors
    from new_donors
    group by acquisition_year, acquisition_channel

),

{%- if has_spend %}

spend_years as (

    select fiscal_year as acquisition_year, channel as acquisition_channel, sum(amount) as spend
    from pocore__event__spend
    group by fiscal_year, channel

),
{%- endif %}

costed as (

    select
        new_donors.*,
        {%- if has_spend %}
        cast(spend_years.spend as {{ float }}) / nullif(channel_years.new_donors, 0)   as acquisition_cost
        {%- else %}
        cast(null as {{ float }})                                                      as acquisition_cost
        {%- endif %}
    from new_donors
    inner join channel_years
        on  channel_years.acquisition_year = new_donors.acquisition_year
        and channel_years.acquisition_channel = new_donors.acquisition_channel
    {%- if has_spend %}
    left join spend_years
        on  spend_years.acquisition_year = new_donors.acquisition_year
        and spend_years.acquisition_channel = new_donors.acquisition_channel
    {%- endif %}

)

select
    costed.person_id,
    costed.first_gift_date,
    costed.acquisition_year,
    {{ pocore_helpers__band_case('costed.first_gift_amount', bands.first_gift_band.bands, bands.first_gift_band.missing) }} as first_gift_band,
    costed.acquisition_channel,
    costed.started_monthly,
    sustainer_starts.first_monthly_month,
    sustainer_starts.first_monthly_year,
    costed.acquisition_cost,
    coalesce(costed.acquisition_cost > 0, false)                                     as is_paid_acquisition,
    costed.days_to_first_gift,
    coalesce(costed.created_at >= min(costed.first_gift_date) over (), false)        as has_gift_history,
    {{ pocore_helpers__band_case('costed.days_to_first_gift', bands.time_to_first_gift_band.bands, bands.time_to_first_gift_band.missing) }} as time_to_first_gift_band
from costed
left join sustainer_starts
    on sustainer_starts.person_id = costed.person_id
