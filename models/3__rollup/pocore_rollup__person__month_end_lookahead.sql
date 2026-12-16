{#
  Outcomes after each month-end (the lookback's rows). Every window is (month_end_date, month_end_date + N days]:
  the month-end day itself is excluded, day N is included.
  A null days_to_next_gift means no qualifying gift in days_observed days, not "never gave".
#}

{%- set windows = pocore_engine_config__kpi_windows() -%}
{%- set retained_windows = pocore_engine_config__kpi_windows('retained') -%}
{%- set long_windows = pocore_engine_config__long_windows() -%}
{%- set max_lookahead = long_windows | max -%}  {#- longest window: bounds the gift join, next_gave_date and days_observed -#}
{%- set revenue_cap = var('revenue_cap') -%}
{%- if revenue_cap is none -%}
    {{ exceptions.raise_compiler_error("po_core: revenue_cap must be a number (it caps per-person revenue so outliers don't swamp means); null is not allowed") }}
{%- endif -%}
{%- set recurring_active_days = var('recurring_active_days') | int -%}

with

pocore_rollup__person__month_end_lookback as (select * from {{ ref('pocore_rollup__person__month_end_lookback') }}),

pocore_base__gift as (select * from {{ ref('pocore_base__gift') }}),

month_ends as (

    select person_id, month_end_date
    from pocore_rollup__person__month_end_lookback

),

-- Refunds stay in: revenue is net of them.
eligible_gifts as (

    select
        person_id, gift_id, gift_date, amount,
        is_qualifying,
        is_recurring_payment,
        is_first_recurring_payment
    from pocore_base__gift
    where is_kpi_eligible

),

-- The join takes the longest window; each column narrows to its own N.
-- retained_Nd: a recurring payment in the last recurring_active_days of the window (same rule as is_recurring_active).
outcomes as (

    select
        month_ends.person_id,
        month_ends.month_end_date,
        min(case when eligible_gifts.is_qualifying then eligible_gifts.gift_date end)    as next_gave_date,
        {%- for w in windows %}
        max(case when eligible_gifts.is_qualifying
                  and eligible_gifts.gift_date <= cast({{ dbt.dateadd('day', w, 'month_ends.month_end_date') }} as date)
                 then 1 else 0 end)                                            as gave_{{ w }}d,
        max(case when eligible_gifts.is_first_recurring_payment
                  and eligible_gifts.gift_date <= cast({{ dbt.dateadd('day', w, 'month_ends.month_end_date') }} as date)
                 then 1 else 0 end)                                            as started_monthly_{{ w }}d,
        coalesce(sum(case when eligible_gifts.gift_date <= cast({{ dbt.dateadd('day', w, 'month_ends.month_end_date') }} as date)
                          then eligible_gifts.amount end), 0)                               as revenue_uncapped_{{ w }}d
        {%- if w in retained_windows %},
        max(case when eligible_gifts.is_recurring_payment
                  and eligible_gifts.gift_date >= cast({{ dbt.dateadd('day', w - recurring_active_days, 'month_ends.month_end_date') }} as date)
                  and eligible_gifts.gift_date <= cast({{ dbt.dateadd('day', w, 'month_ends.month_end_date') }} as date)
                 then 1 else 0 end)                                            as retained_{{ w }}d
        {%- endif %}
        {%- if not loop.last %},{% endif %}
        {%- endfor %}
        {%- for w in long_windows %},
        max(case when eligible_gifts.is_qualifying
                  and eligible_gifts.gift_date <= cast({{ dbt.dateadd('day', w, 'month_ends.month_end_date') }} as date)
                 then 1 else 0 end)                                            as gave_{{ w }}d,
        coalesce(sum(case when eligible_gifts.gift_date <= cast({{ dbt.dateadd('day', w, 'month_ends.month_end_date') }} as date)
                          then eligible_gifts.amount end), 0)                               as revenue_uncapped_{{ w }}d
        {%- endfor %}
    from month_ends
    left join eligible_gifts
        on  eligible_gifts.person_id  = month_ends.person_id
        and eligible_gifts.gift_date > month_ends.month_end_date
        and eligible_gifts.gift_date <= cast({{ dbt.dateadd('day', max_lookahead, 'month_ends.month_end_date') }} as date)
    group by month_ends.person_id, month_ends.month_end_date

)

select
    person_id,
    month_end_date,
    next_gave_date,
    {{ dbt.datediff('month_end_date', 'next_gave_date', 'day') }}                         as days_to_next_gift,
    least({{ dbt.datediff('month_end_date', pocore_client_config__as_of_date(), 'day') }}, {{ max_lookahead }}) as days_observed,
    {%- for w in windows %}
    gave_{{ w }}d,
    started_monthly_{{ w }}d,
    {{ pocore_helpers__clamp('revenue_uncapped_' ~ w ~ 'd', 0, revenue_cap) }}         as revenue_{{ w }}d,
    revenue_uncapped_{{ w }}d,
    {%- if w in retained_windows %}
    retained_{{ w }}d,
    {%- endif %}
    (cast({{ dbt.dateadd('day', w, 'month_end_date') }} as date) <= {{ pocore_client_config__as_of_date() }}) as is_complete_{{ w }}d
    {%- if not loop.last %},{% endif %}
    {%- endfor %}
    {%- for w in long_windows %},
    gave_{{ w }}d,
    revenue_uncapped_{{ w }}d,
    (cast({{ dbt.dateadd('day', w, 'month_end_date') }} as date) <= {{ pocore_client_config__as_of_date() }}) as is_complete_{{ w }}d
    {%- endfor %}
from outcomes
