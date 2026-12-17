{#- Always built: the cohort module has no switch. No rows without spend_model (the only source of acquisition_cost). -#}
{#
  One row per acquisition channel x recruiting year (fiscal year of first gift), donors with a recruitment cost
  only. Did recruiting pay for itself, and how fast? Doesn't subtract the cost of keeping donors.
  A month counts as finished only when the LAST donor recruited in the row has completed it; numbers for
  unfinished months are null, so every number covers every donor in the row.
#}

{%- set max_months = 60 -%}
{%- set float = dbt.type_float() -%}
{%- set as_of = pocore_client_config__as_of_date() -%}

with

pocore__event__gift as (select * from {{ ref('pocore__event__gift') }}),

pocore__cohort__person_acquisition as (select * from {{ ref('pocore__cohort__person_acquisition') }}),

donors as (

    select
        person_id,
        acquisition_channel,
        acquisition_cost,
        first_gift_date,
        acquisition_year                                                    as recruiting_year
    from pocore__cohort__person_acquisition
    where acquisition_cost > 0

),

-- Refunds are included as negative amounts.
eligible_gifts as (

    select
        pocore__event__gift.person_id,
        pocore__event__gift.gift_date,
        pocore__event__gift.amount
    from pocore__event__gift
    inner join donors
        on donors.person_id = pocore__event__gift.person_id
    where pocore__event__gift.is_kpi_eligible

),

-- month k = [first + (k-1) months, first + k months). datediff('month') counts calendar-month boundaries,
-- so it is corrected by day of month: first gift 10 Jan -> 9 Feb is month 1, 10 Feb is month 2.
gift_months as (

    select
        donors.acquisition_channel,
        donors.recruiting_year,
        eligible_gifts.amount,
        case
            when eligible_gifts.gift_date
                 >= cast({{ dbt.dateadd('month', dbt.datediff('donors.first_gift_date', 'eligible_gifts.gift_date', 'month'), 'donors.first_gift_date') }} as date)
                then {{ dbt.datediff('donors.first_gift_date', 'eligible_gifts.gift_date', 'month') }} + 1
            else {{ dbt.datediff('donors.first_gift_date', 'eligible_gifts.gift_date', 'month') }}
        end                                                                          as month_number
    from eligible_gifts
    inner join donors
        on donors.person_id = eligible_gifts.person_id
    where eligible_gifts.gift_date >= donors.first_gift_date

),

raised_by_month as (

    select acquisition_channel, recruiting_year, month_number, sum(amount) as raised
    from gift_months
    where month_number between 1 and {{ max_months }}
    group by acquisition_channel, recruiting_year, month_number

),

channel_years as (

    select
        acquisition_channel,
        recruiting_year,
        count(*)                                                                     as new_donors,
        sum(acquisition_cost)                                                        as total_cost,
        max(first_gift_date)                                                         as last_first_gift_date
    from donors
    group by acquisition_channel, recruiting_year

),

months as (
    select cast(generated_number as {{ dbt.type_int() }}) as month_number
    from ({{ dbt.generate_series(max_months) }}) as series
),

channel_year_months as (

    select
        channel_years.acquisition_channel,
        channel_years.recruiting_year,
        months.month_number,
        channel_years.new_donors,
        cast(channel_years.total_cost as {{ float }}) / channel_years.new_donors      as cost_per_new_donor,
        sum(coalesce(raised_by_month.raised, 0)) over (
            partition by channel_years.acquisition_channel, channel_years.recruiting_year
            order by months.month_number rows between unbounded preceding and current row)
            / cast(channel_years.new_donors as {{ float }})                          as raised_per_donor,
        -- finished = the last-recruited donor's month k ended on or before as_of
        cast({{ dbt.dateadd('month', 'months.month_number', 'channel_years.last_first_gift_date') }} as date)
            <= cast({{ dbt.dateadd('day', 1, as_of) }} as date)                      as is_finished
    from channel_years
    cross join months
    left join raised_by_month
        on  raised_by_month.acquisition_channel = channel_years.acquisition_channel
        and raised_by_month.recruiting_year     = channel_years.recruiting_year
        and raised_by_month.month_number        = months.month_number

)

-- new_donors and cost_per_new_donor are the same on every month row; max just carries them.
select
    acquisition_channel,
    recruiting_year,
    max(new_donors)                                                                  as new_donors,
    max(cost_per_new_donor)                                                          as cost_per_new_donor,
    {%- for m in [3, 6, 12, 24, 36] %}
    max(case when month_number = {{ m }} and is_finished then raised_per_donor end)  as raised_per_donor_{{ m }}m,
    {%- endfor %}
    -- return per $1 of recruitment cost: raised per donor / cost per new donor (1.0 = paid back)
    {%- for m in [3, 6, 12, 24, 36] %}
    max(case when month_number = {{ m }} and is_finished then raised_per_donor / cost_per_new_donor end) as return_per_dollar_{{ m }}m,
    {%- endfor %}
    min(case when is_finished and raised_per_donor >= cost_per_new_donor then month_number end) as payback_months,
    coalesce(max(case when is_finished then month_number end), 0)                    as months_finished
from channel_year_months
group by acquisition_channel, recruiting_year
