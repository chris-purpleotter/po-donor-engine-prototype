{#
  Gifts that look like recurring payments but arrived as one_time (schedule linking broken).
  Returns gift_id, person_id, gift_date, amount, pattern ('partial' | 'full').
    partial: same donor + amount as one of their RECURRING gifts, ~1 month apart
    full:    3+ one_time gifts of the identical amount at ~monthly intervals
  "~ monthly" = 25 to 35 days apart. Refunds and KPI-ineligible gifts are ignored: the check protects the KPIs,
  and ineligible gifts (an employer's matching gifts) repeat the same amount monthly by nature.
  A gift can match both patterns, and then appears once per pattern.
  Used by the pocore_suspected_unlinked_recurring test (warn) and pocore_admin__health.

    gifts_relation  any relation with gift_id, person_id, gift_date, amount, gift_type, is_refund, is_kpi_eligible
                    (the test passes the model it is attached to; health passes pocore_input__gifts)
#}

{% macro pocore_sql__suspected_unlinked_recurring(gifts_relation) %}
with gifts as (

    select gift_id, person_id, gift_date, amount, gift_type
    from {{ gifts_relation }}
    where not is_refund
      and is_kpi_eligible

),

-- Partial pattern: a one_time gift with the same donor + amount as one of their RECURRING
-- gifts, ~1 month before or after it (the schedule link broke for some payments only).
-- distinct: one row per suspect gift even if it is near several recurring gifts.
partial_break as (

    select distinct
        one_time.gift_id, one_time.person_id, one_time.gift_date, one_time.amount,
        'partial' as pattern
    from gifts as one_time
    inner join gifts as recurring
        on  recurring.person_id  = one_time.person_id
        and recurring.amount    = one_time.amount
        and recurring.gift_type = 'recurring'
        and abs({{ dbt.datediff('recurring.gift_date', 'one_time.gift_date', 'day') }}) between 25 and 35
    where one_time.gift_type = 'one_time'

),

-- Full pattern: 3+ one_time gifts of the identical amount at ~monthly intervals (the whole
-- schedule may have arrived unlinked).
-- Step 1: days since the person's previous one_time gift of the same amount
-- (gift_id breaks ties between gifts on the same day).
one_time_gaps as (

    select
        gift_id, person_id, gift_date, amount,
        {{ dbt.datediff(
            'lag(gift_date) over (partition by person_id, amount order by gift_date, gift_id)',
            'gift_date', 'day') }} as days_since_prev_same_amount
    from gifts
    where gift_type = 'one_time'

),

-- Step 2: person + amount series with 2+ monthly gaps (= 3+ gifts on a monthly rhythm).
-- The gaps need not be back to back.
monthly_runs as (

    select person_id, amount
    from one_time_gaps
    where days_since_prev_same_amount between 25 and 35
    group by person_id, amount
    having count(*) >= 2

),

-- Step 3: every one_time gift in those series is a suspect, including any that are not
-- themselves ~a month from the previous one.
full_break as (

    select one_time_gaps.gift_id, one_time_gaps.person_id, one_time_gaps.gift_date, one_time_gaps.amount, 'full' as pattern
    from one_time_gaps
    inner join monthly_runs
        on monthly_runs.person_id = one_time_gaps.person_id and monthly_runs.amount = one_time_gaps.amount

)

select * from partial_break
union all
select * from full_break
{% endmacro %}
