{#- Always built, like the rest of the cohort module: without cost data (no spend_model and no client cost) it
    has no rows. -#}

{#
  pocore__cohort__channel_payback — ONE ROW PER ACQUISITION CHANNEL x RECRUITING YEAR (v0.17.0).
  "Did recruiting through this channel pay for itself, and how fast?" Dollars next to dollars, and only
  finished numbers: a number either covers every donor in the row, or it is null ("not yet").

    acquisition_channel   people.acquisition_channel ('unknown' when empty)
    recruiting_year       fiscal year of the donors' first gift (the cohort_year elsewhere)
    new_donors            new donors with a recruitment cost (paid_people_started elsewhere)
    cost_per_new_donor    their recruitment cost / new_donors (the channel's spend that year / its new
                          donors that year, or the client's own per-person cost)
    raised_per_donor_3m, _6m, _12m, _24m
                          everything they gave (one-time and monthly, refunds subtracted) from their first
                          gift up to 3 / 6 / 12 / 24 months after it, / new_donors. Null until EVERY donor
                          in the row has reached that month.
    payback_months        the first month (counted from the first gift: month 1 = the first gift date up
                          to one month later) by which raised per donor reached cost per new donor.
                          Null = not paid back in the months finished so far.
    months_finished       how many months every donor in the row has reached (up to 60): how far the row
                          can be judged. payback_months null with months_finished 60 = not paid back in 5 years.

  Month k for a donor is [first gift date, first gift date + k months): the same windows as the cohort
  tables' value_to_date, so raised_per_donor_12m here = paid_value_to_date at age 12 there for a
  finished row. Before the cost of looking after donors. Individuals only, KPI-eligible gifts only.

  "Finished" for a row: a month counts only when the LAST donor recruited in that channel-year has
  completed it, so every donor in the row contributes a whole window. Earlier donors' later gifts
  still go into their own month numbers; only the cut-off is set by the last donor.

  Inputs: pocore__cohort__person_acquisition (who had a cost, how much, first gift date), pocore__event__gift.
#}

{%- set max_months = 60 -%}
{%- set float = dbt.type_float() -%}
{%- set as_of = pocore_client_config__as_of_date() -%}

with

pocore__event__gift as (select * from {{ ref('pocore__event__gift') }}),

pocore__cohort__person_acquisition as (select * from {{ ref('pocore__cohort__person_acquisition') }}),

-- One row per new donor with a recruitment cost above $0 (the only donors this table is about): channel, cost,
-- first gift date, recruiting year. pocore__cohort__person_acquisition is individuals only, channel 'unknown' when empty.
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

-- Their KPI-eligible gifts (refunds included, as negative amounts).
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

-- Which month since the first gift each gift falls in: month k = [first + (k-1) months, first + k months).
-- datediff('month') counts calendar-month boundaries crossed (d). The gift is in month d + 1 if it
-- is on or after first + d months (it has passed the same day-of-month), otherwise in month d.
-- E.g. first gift 10 Jan: a gift on 9 Feb is month 1, on 10 Feb month 2. A gift on the first
-- gift date itself has d = 0 and is month 1.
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

-- Net raised per channel x recruiting year x month number (months beyond 60 are ignored).
raised_by_month as (

    select acquisition_channel, recruiting_year, month_number, sum(amount) as raised
    from gift_months
    where month_number between 1 and {{ max_months }}
    group by acquisition_channel, recruiting_year, month_number

),

-- One row per output row: channel x recruiting year.
channel_years as (

    select
        acquisition_channel,
        recruiting_year,
        count(*)                                                                     as new_donors,
        sum(acquisition_cost)                                                        as total_cost,
        -- a month is finished for the row when the LAST donor recruited has reached it
        max(first_gift_date)                                                         as last_first_gift_date
    from donors
    group by acquisition_channel, recruiting_year

),

-- 1 .. 60
months as (
    select cast(generated_number as {{ dbt.type_int() }}) as month_number
    from ({{ dbt.generate_series(max_months) }}) as series
),

-- Every channel-year x month 1..60: cumulative raised per donor up to that month (a running sum;
-- months with no gifts add 0), and whether that month is finished for the whole row.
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
        -- month k's window ends the day before last_first_gift_date + k months: on or before as_of
        cast({{ dbt.dateadd('month', 'months.month_number', 'channel_years.last_first_gift_date') }} as date)
            <= cast({{ dbt.dateadd('day', 1, as_of) }} as date)                      as is_finished
    from channel_years
    cross join months
    left join raised_by_month
        on  raised_by_month.acquisition_channel = channel_years.acquisition_channel
        and raised_by_month.recruiting_year     = channel_years.recruiting_year
        and raised_by_month.month_number        = months.month_number

)

-- Collapse the 60 months to one row. new_donors and cost_per_new_donor are the same on every month
-- row (max just carries them). The checkpoints and payback only look at finished months.

select
    acquisition_channel,
    recruiting_year,
    max(new_donors)                                                                  as new_donors,
    max(cost_per_new_donor)                                                          as cost_per_new_donor,
    {%- for m in [3, 6, 12, 24] %}
    max(case when month_number = {{ m }} and is_finished then raised_per_donor end)  as raised_per_donor_{{ m }}m,
    {%- endfor %}
    min(case when is_finished and raised_per_donor >= cost_per_new_donor then month_number end) as payback_months,
    coalesce(max(case when is_finished then month_number end), 0)                    as months_finished
from channel_year_months
group by acquisition_channel, recruiting_year
