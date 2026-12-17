{#
  One row per new individual donor. acquisition_cost = the channel's spend in the donor's acquisition
  fiscal year / the channel's new donors that year (fiscal year, not month: spend and first gifts often
  land in different months). Null without spend. Spend in a channel-year with no new donors is not allocated.
#}

{%- set has_spend = var('spend_model', none) is not none -%}
{%- set float = dbt.type_float() -%}
{%- set bands = pocore_engine_config__bands() -%}

with

pocore__event__gift as (select * from {{ ref('pocore__event__gift') }}),

pocore__entity__person as (select * from {{ ref('pocore__entity__person') }}),

-- The month of the first recurring payment: month 1 of pocore__cohort__person_sustainer_month, which reads its
-- cost from here (a refund alone never starts anyone).
sustainer_starts as (

    select
        pocore__event__gift.person_id,
        cast({{ dbt.date_trunc('month', 'min(pocore__event__gift.gift_date)') }} as date)   as first_monthly_month
    from pocore__event__gift
    inner join pocore__entity__person
        on pocore__entity__person.person_id = pocore__event__gift.person_id
    where pocore__event__gift.gift_type = 'recurring'
      and pocore__event__gift.is_kpi_eligible
      and not pocore__event__gift.is_refund
      and pocore__event__gift.amount > 0
      and pocore__entity__person.person_type = 'individual'
    group by pocore__event__gift.person_id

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
    {{ pocore_helpers__fiscal_year('sustainer_starts.first_monthly_month') }}       as first_monthly_year,
    costed.acquisition_cost,
    coalesce(costed.acquisition_cost > 0, false)                                     as is_paid_acquisition,
    costed.days_to_first_gift,
    coalesce(costed.created_at >= min(costed.first_gift_date) over (), false)        as has_gift_history,
    {{ pocore_helpers__band_case('costed.days_to_first_gift', bands.time_to_first_gift_band.bands, bands.time_to_first_gift_band.missing) }} as time_to_first_gift_band
from costed
left join sustainer_starts
    on sustainer_starts.person_id = costed.person_id
