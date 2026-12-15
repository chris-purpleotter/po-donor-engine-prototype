{#
  pocore_rollup__person__month_end_lookahead — what each person did AFTER each month-end (SPEC §4).
  One row per person x month_end_date (the lookback's month-ends; each is the anchor of its windows). Experiment
  readouts will use the same windows anchored on the client's assigned_date, in their own
  model (DESIGN §9.6), not as extra rows here. Wide: one column per KPI x window. Windows are FIXED by the engine
  (pocore_engine_config__kpi_windows(): 30/90/180/365; retained only 90/180/365), so every client gets
  the same columns.

  Gifts: KPI-eligible gifts from pocore_event__gift (refunds included, so revenue is net); the
  flags is_qualifying / is_first_recurring_payment / is_recurring_payment come from there too.
  Every window is (anchor, anchor + N days]: the month-end itself is NOT included (it belongs to
  the looking-back side), day anchor + N is.

  KPIs (per-person; rate or capped mean — the KPI rule):
    gave_Nd     1 if a QUALIFYING gift arrives in (anchor, anchor + N days], else 0.
                Qualifying = non-refund eligible gift that is one-time, OR the first
                payment of a recurring schedule (a new sign-up). Routine recurring
                payments don't count; upgrades don't count (day one).
    started_monthly_Nd  1 if the person signs up to a NEW monthly plan (the first payment of a
                recurring schedule) in (anchor, anchor + N days], else 0. Converting one-time
                donors (or prospects) to monthly giving.
    revenue_Nd  net eligible giving in the window, floored at 0 and capped at
                `revenue_cap`. revenue_uncapped_Nd kept for descriptive use.
    retained_Nd 1 if the donor is still an active sustainer on day anchor + N: a recurring
                payment in the `recurring_active_days` (45) days up to and including that day.
                The same rule that puts donors in the sustainer segment (D6). The headline
                KPI for sustainers, where "gave a qualifying gift" is the wrong question.
                Needs N > recurring_active_days (only gifts after the anchor are looked at),
                so there is no retained_30d.
    is_complete_Nd  the whole window has elapsed by as_of. Incomplete windows are
                    partial and must never be treated as final.
    next_gave_date  the date of the first QUALIFYING gift in the 1095 days after the month-end (the
                    longest window); null if none. The same gifts gave_Nd counts, so gave_Nd = 1
                    exactly when next_gave_date <= anchor + N days.
    days_to_next_gift   days from the month-end to next_gave_date; null if none.
    days_observed   days from the month-end to as_of, at most 1095: how long we have watched. A null
                    days_to_next_gift means "no gift in days_observed days", never "never gave"
                    (survival data: the time to the event plus how long we watched).

  LONG-RUN windows (pocore_engine_config__long_windows(): 730, 1095 days; v0.11.0): gave_Nd,
  revenue_uncapped_Nd and is_complete_Nd only, with the same definitions. Not KPI windows: no
  baselines, power or test options are built for them.
#}

{%- set windows = pocore_engine_config__kpi_windows() -%}
{%- set retained_windows = pocore_engine_config__kpi_windows('retained') -%}
{%- set long_windows = pocore_engine_config__long_windows() -%}
{%- set max_lookahead = long_windows | max -%}  {#- longest window of all (1095): bounds the gift join, next_gave_date and days_observed -#}
{%- set revenue_cap = var('revenue_cap') -%}
{%- if revenue_cap is none -%}
    {{ exceptions.raise_compiler_error("po_core: revenue_cap must be a number (it caps per-person revenue so outliers don't swamp means); null is not allowed") }}
{%- endif -%}
{%- set recurring_active_days = var('recurring_active_days') | int -%}

with

pocore_rollup__person__month_end_lookback as (select * from {{ ref('pocore_rollup__person__month_end_lookback') }}),

pocore_event__gift as (select * from {{ ref('pocore_event__gift') }}),

month_ends as (

    select person_id, month_end_date
    from pocore_rollup__person__month_end_lookback

),

-- Eligible gifts (refunds included) with the engine's gift-level definitions (pocore_event__gift).
eligible_gifts as (

    select
        person_id, gift_id, gift_date, amount,
        is_qualifying,
        is_recurring_payment,
        is_first_recurring_payment
    from pocore_event__gift
    where is_kpi_eligible

),

-- Each anchor joined to the person's gifts in the longest window after it (the join), then each
-- column narrows to its own window with a `gift_date <= anchor + N days` condition. A person with
-- no gifts in range keeps their row (left join): 0 for flags and revenue, null next_gave_date.
-- retained_Nd looks only at the last recurring_active_days of its window:
-- [anchor + N - recurring_active_days, anchor + N], the same test as is_recurring_active.
outcomes as (

    select
        month_ends.person_id,
        month_ends.month_end_date,
        min(case when eligible_gifts.is_qualifying then eligible_gifts.gift_date end)    as next_gave_date,  -- the join stops at 1095 days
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
        {#- long-run windows: gave and revenue only (a Jinja comment: the leading comma below
            must not land inside a SQL comment) #}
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

-- Cap revenue (floor 0, ceiling revenue_cap) and mark which windows have fully elapsed by as_of.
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
