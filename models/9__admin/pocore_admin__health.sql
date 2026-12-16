{#
  One row per check (finance_match: one per fiscal year). Things that pass the dbt tests but need a human
  look. Reads the input as delivered, not the base models.
#}

{%- set float = dbt.type_float() -%}
{%- set str = dbt.type_string() -%}
{%- set lookback = var('snapshot_lookback_months') | int -%}
{%- set finance_model = var('finance_totals_model', none) -%}
{%- set tolerance = var('finance_tolerance_pct') | float -%}
{%- set modules_on = [] -%}
{#- keep in step with the known modules in pocore_client_config__module_enabled -#}
{%- for m in ['experiment', 'insights'] -%}
    {%- if pocore_client_config__module_enabled(m) %}{% do modules_on.append(m) %}{% endif -%}
{%- endfor -%}
{#- latest complete month: the last month that ends on or before as_of -#}
{%- set last_complete_month_sql = "cast(" ~ dbt.dateadd('month', -1, dbt.date_trunc('month', dbt.dateadd('day', 1, pocore_client_config__as_of_date()))) ~ " as date)" -%}

with

pocore_input__gifts as (select * from {{ ref('pocore_input__gifts') }}),

pocore_input__people as (select * from {{ ref('pocore_input__people') }}),

all_gifts as (
    select * from pocore_input__gifts
),

gifts_to_as_of as (
    select * from all_gifts where gift_date <= {{ pocore_client_config__as_of_date() }}
),

-- real_gifts here = not refunds (eligibility ignored)
gifts_by_month as (
    select
        cast({{ dbt.date_trunc('month', 'gift_date') }} as date)                       as gift_month,
        count(*)                                                                         as gifts,
        count(case when not is_refund then 1 end)                                        as real_gifts,
        count(case when not is_refund and gift_type = 'recurring' then 1 end)            as recurring_gifts
    from gifts_to_as_of
    group by cast({{ dbt.date_trunc('month', 'gift_date') }} as date)
),

-- as_of's month and the (snapshot_lookback_months - 1) months before it
month_spine as (
    select cast({{ dbt.dateadd('month', '-(cast(series.generated_number as ' ~ dbt.type_int() ~ ') - 1)', dbt.date_trunc('month', pocore_client_config__as_of_date())) }} as date) as gift_month
    from ({{ dbt.generate_series(lookback) }}) as series
),

-- months before the first gift don't count as gaps
empty_months as (
    select count(*) as n
    from month_spine
    left join gifts_by_month on gifts_by_month.gift_month = month_spine.gift_month
    where gifts_by_month.gift_month is null
      and month_spine.gift_month >= (select min(gift_month) from gifts_by_month)
),

-- latest complete month vs the 12 months before it
recurring_share as (
    select
        max(case when gift_month = {{ last_complete_month_sql }}
                 then cast(recurring_gifts as {{ float }}) / nullif(real_gifts, 0) end)        as latest_share,
        cast(sum(case when gift_month <  {{ last_complete_month_sql }}
                       and gift_month >= cast({{ dbt.dateadd('month', -12, last_complete_month_sql) }} as date)
                      then recurring_gifts end) as {{ float }})
          / nullif(sum(case when gift_month <  {{ last_complete_month_sql }}
                             and gift_month >= cast({{ dbt.dateadd('month', -12, last_complete_month_sql) }} as date)
                            then real_gifts end), 0)                                          as prior_12m_share
    from gifts_by_month
),

-- same heuristic as the pocore_suspected_unlinked_recurring test
unlinked as (
    select count(distinct gift_id) as n
    from ({{ pocore_sql__suspected_unlinked_recurring(ref('pocore_input__gifts')) }}) as unlinked
),

-- extra copies beyond the first: allowed, but a source duplicate looks exactly like this
possible_duplicates as (
    select coalesce(sum(gifts_in_set - 1), 0) as n
    from (
        select person_id, gift_date, amount, count(*) as gifts_in_set
        from gifts_to_as_of
        where not is_refund
          and is_kpi_eligible   -- eligible only: an employer's same-day matching gifts are separate payments
        group by person_id, gift_date, amount
        having count(*) > 1
    ) as same_day_same_amount
),

last_12m as (
    select
        sum(amount)                                                                      as net_all,
        sum(case when is_kpi_eligible then amount end)                                   as net_eligible,
        count(distinct case when is_kpi_eligible and not is_refund then person_id end)    as active_donors
    from gifts_to_as_of
    where gift_date > cast({{ dbt.dateadd('month', -12, pocore_client_config__as_of_date()) }} as date)
),

{%- if finance_model %}
-- all gifts, every date, including after as_of
engine_by_year as (
    select {{ pocore_helpers__fiscal_year('gift_date') }} as giving_year, sum(amount) as engine_net
    from all_gifts
    group by {{ pocore_helpers__fiscal_year('gift_date') }}
),

finance as (
    select
        finance_totals.giving_year,
        cast(finance_totals.finance_revenue as {{ float }})                                           as finance_revenue,
        cast(coalesce(engine_by_year.engine_net, 0) as {{ float }})                                   as engine_net
    from {{ ref(project_name, finance_model) }} as finance_totals
    left join engine_by_year
        on engine_by_year.giving_year = finance_totals.giving_year
),
{%- endif %}

checks as (

    select 'data_freshness' as check_id, 'all' as scope,
           'Days between the latest gift and as_of (yesterday): a stalled source sync shows here' as description,
           cast({{ dbt.datediff('max(gift_date)', pocore_client_config__as_of_date(), 'day') }} as {{ float }}) as value,
           cast(7 as {{ float }}) as threshold,
           case when {{ dbt.datediff('max(gift_date)', pocore_client_config__as_of_date(), 'day') }} > 7 then 'warn' else 'ok' end as status,
           'latest gift ' || cast(max(gift_date) as {{ str }}) as detail
    from gifts_to_as_of

    union all
    select 'gifts_after_as_of', 'all',
           'Gifts dated after as_of (data through): in reconciliation, not in the engine',
           cast(count(*) as {{ float }}), cast(null as {{ float }}), 'info',
           cast(null as {{ str }})
    from all_gifts where gift_date > {{ pocore_client_config__as_of_date() }}

    union all
    select 'months_without_gifts', 'all',
           'Months in the lookback (from the first gift on) with no gifts at all',
           cast(n as {{ float }}), cast(0 as {{ float }}),
           case when n > 0 then 'warn' else 'ok' end,
           cast(null as {{ str }})
    from empty_months

    union all
    select 'recurring_share_drop', 'all',
           'Recurring share of gifts in the latest complete month, relative to the 12 months before (1 = same)',
           latest_share / nullif(prior_12m_share, 0), cast(0.5 as {{ float }}),
           case when prior_12m_share is null or prior_12m_share = 0 then 'info'
                when coalesce(latest_share, 0) / prior_12m_share < 0.5 then 'warn'
                else 'ok' end,
           case when prior_12m_share is null or prior_12m_share = 0 then 'no recurring giving in the prior 12 months'
                else 'latest ' || cast(round(cast(latest_share as numeric), 3) as {{ str }})
                     || ' vs prior ' || cast(round(cast(prior_12m_share as numeric), 3) as {{ str }}) end
    from recurring_share

    union all
    select 'suspected_unlinked_recurring', 'all',
           'One-time gifts that look like monthly payments (schedule linking may be broken)',
           cast(n as {{ float }}), cast(0 as {{ float }}),
           case when n > 0 then 'warn' else 'ok' end,
           cast(null as {{ str }})
    from unlinked

    union all
    select 'possible_duplicate_gifts', 'all',
           'KPI-eligible gifts by the same person on the same day for the same amount (extra copies): source duplicates?',
           cast(n as {{ float }}), cast(0 as {{ float }}),
           case when n > 0 then 'warn' else 'ok' end,
           cast(null as {{ str }})
    from possible_duplicates

    union all
    select 'eligible_share_12m', 'all',
           'KPI-eligible share of net revenue, last 12 months',
           cast(net_eligible as {{ float }}) / nullif(cast(net_all as {{ float }}), 0),
           cast(null as {{ float }}), 'info', cast(null as {{ str }})
    from last_12m

    union all
    select 'active_donors_12m', 'all',
           'Donors with a real KPI-eligible gift in the last 12 months',
           cast(active_donors as {{ float }}), cast(null as {{ float }}), 'info', cast(null as {{ str }})
    from last_12m

    union all
    select 'donors_total', 'all', 'Donors in the canonical input',
           cast(count(*) as {{ float }}), cast(null as {{ float }}), 'info', cast(null as {{ str }})
    from pocore_input__people

    union all
    select 'gifts_total', 'all', 'Gifts in the canonical input (all dates)',
           cast(count(*) as {{ float }}), cast(null as {{ float }}), 'info', cast(null as {{ str }})
    from all_gifts

    union all
    {%- if finance_model %}
    select 'finance_match', cast(giving_year as {{ str }}),
           'Engine net revenue (all gifts) vs finance-reported revenue, % difference',
           100 * (engine_net - finance_revenue) / nullif(finance_revenue, 0),
           cast({{ tolerance }} as {{ float }}),
           case when abs(100 * (engine_net - finance_revenue) / nullif(finance_revenue, 0)) > {{ tolerance }}
                then 'warn' else 'ok' end,
           'engine ' || cast(round(cast(engine_net as numeric), 0) as {{ str }})
               || ' vs finance ' || cast(round(cast(finance_revenue as numeric), 0) as {{ str }})
    from finance
    {%- else %}
    select 'finance_match', 'all',
           'Engine net revenue vs finance-reported revenue',
           cast(null as {{ float }}), cast(null as {{ float }}), 'info',
           'not supplied: set var finance_totals_model to a (giving_year, finance_revenue) model or seed'
    {%- endif %}

)

-- run context on every row, so a screenshot says which settings produced it
select
    checks.*,
    {{ pocore_client_config__as_of_date() }}                                                     as as_of,
    {{ var('fiscal_year_start_month') }}                                as fiscal_year_start_month,
    '{{ modules_on | join(", ") }}'                                     as modules_on
from checks
