{{ config(enabled=pocore_client_config__module_enabled('cohort')) }}

{#
  pocore_cohort__person__acquisition_cost — ONE ROW PER NEW DONOR (v0.13.0): what it cost to recruit
  them. Every cost number in the cohort tables comes from here.

    acquisition_year         fiscal year of the donor's first gift
    acquisition_channel      people.acquisition_channel ('unknown' when empty)
    started_monthly          the first gift was a recurring payment
    allocated_cost           from spend (spend_model): the channel's spend in that fiscal year /
                             the channel's new donors that year. Null without spend for that channel-year.
    acquisition_cost         the client's own per-person cost (attr_acquisition_cost, when given)
                             or else allocated_cost. Used by the first-gift cohorts.
    acquisition_cost_monthly the same, for monthly-donor cohorts, but only where most of the
                             channel's new donors that year started monthly (a face-to-face
                             programme, not a mailing that brings in a few monthly donors).
                             Spend doesn't say which donors it bought, so a channel's cost per
                             MONTHLY sign-up is only meaningful when its new donors are mostly
                             monthly. A client-given per-person cost is always used.

  By fiscal year, not month: spend and first payments often fall in different months (sign up in
  March, first payment in April). Spend for a channel-year with no new donors is not allocated
  (see the test assert_spend_allocation). Individuals only, like every cohort.
#}

{%- set has_attr = 'acquisition_cost' in var('people_extra_columns') -%}
{%- set has_spend = var('spend_model', none) is not none -%}
{%- set float = dbt.type_float() -%}

with

pocore_foundation__gift as (select * from {{ ref('pocore_foundation__gift') }}),

pocore_foundation__person as (select * from {{ ref('pocore_foundation__person') }}),

{%- if has_spend %}

pocore_foundation__spend as (select * from {{ ref('pocore_foundation__spend') }}),
{%- endif %}

new_donors as (

    select
        pocore_foundation__gift.person_id,
        {{ pocore_helpers__fiscal_year('pocore_foundation__gift.gift_date') }}    as acquisition_year,
        coalesce(pocore_foundation__person.acquisition_channel, 'unknown')       as acquisition_channel,
        (pocore_foundation__gift.gift_type = 'recurring')                         as started_monthly,
        {%- if has_attr %}
        cast(pocore_foundation__person.attr_acquisition_cost as {{ float }})    as given_cost
        {%- else %}
        cast(null as {{ float }})                                                as given_cost
        {%- endif %}
    from pocore_foundation__gift
    inner join pocore_foundation__person
        on pocore_foundation__person.person_id = pocore_foundation__gift.person_id
    where pocore_foundation__gift.is_first_gift
      and pocore_foundation__person.person_type = 'individual'

),

channel_years as (

    select
        acquisition_year,
        acquisition_channel,
        count(*)                                                       as new_donors,
        count(case when started_monthly then 1 end)                    as new_monthly_donors
    from new_donors
    group by acquisition_year, acquisition_channel

),

{%- if has_spend %}

spend_years as (

    select fiscal_year as acquisition_year, channel as acquisition_channel, sum(amount) as spend
    from pocore_foundation__spend
    group by fiscal_year, channel

),
{%- endif %}

costed as (

    select
        new_donors.*,
        {%- if has_spend %}
        cast(spend_years.spend as {{ float }}) / nullif(channel_years.new_donors, 0)   as allocated_cost,
        {%- else %}
        cast(null as {{ float }})                                                      as allocated_cost,
        {%- endif %}
        (2 * channel_years.new_monthly_donors >= channel_years.new_donors)             as is_mostly_monthly_channel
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
    person_id,
    acquisition_year,
    acquisition_channel,
    started_monthly,
    allocated_cost,
    coalesce(given_cost, allocated_cost)                                            as acquisition_cost,
    coalesce(given_cost, case when is_mostly_monthly_channel then allocated_cost end) as acquisition_cost_monthly
from costed
