{#
  pocore_group__baselines__month — how each group has historically performed (SPEC §3.1).
  INTERNAL metrics layer: the long table that pocore_group__power and pocore__group__month
  read from. Not exposed to business users: it is long (one row per KPI x window), so
  summing a column across rows double-counts people.

  ONE ROW = one group x one KPI x one outcome window x one anchor date (a month-end).
  "Of the people in this group at this month-end, what share did X in the next N days?"

  Inputs (all FOUNDATION or this module, so every number traces back to rows an analyst can query):
    pocore_foundation__person__group__month_end       who was in each group at each month-end
    pocore_foundation__person__month_end  what each person did in the N days after that
                                          month-end (gave_90d, retained_365d, revenue_90d ...)

  The KPIs, in plain words:
    kpi 'gave'              metric_type 'rate'  value = share who gave a qualifying gift
    kpi 'retained'          metric_type 'rate'  value = share still an active sustainer at window end
    kpi 'started_monthly'   metric_type 'rate'  value = share who signed up to a new monthly plan
    kpi 'revenue_per_donor' metric_type 'mean'  value = average capped revenue per person
                                                value_uncapped = the same, uncapped
  variance (what pocore_group__power needs to size a test):
    rate KPIs: p(1-p), the variance of a yes/no outcome with success share p
    mean KPI:  the sample variance of capped revenue across the group's people (0 if one person)

  revenue_gap_per_success (rate KPIs only): average capped revenue among the people who
  succeeded, minus the average among those who didn't, over the same window. "What one extra
  success has been worth", observationally (not causal). Used for the value-of-a-lift figures
  in pocore__group. Null for the mean KPI.

  group_label / group_source are descriptive columns carried through unchanged.

  Rows whose window hasn't fully elapsed by as_of are kept but flagged (is_window_complete =
  false): they are partial and must never be pooled or reported as final.

  Jinja loop names below: w = an outcome window in days, k = a KPI (measure) id.
  Not every KPI has every window (retained has no 30-day window), hence the
  `if w in pocore_engine_config__kpi_windows(k)` filter on the KPI loops.
#}

{%- set windows = pocore_engine_config__kpi_windows() -%}
{%- set measure_ids = pocore_engine_config__measure_ids() -%}
{%- set desc_cols = ['group_label', 'group_source'] -%}
{%- set float_type = dbt.type_float() -%}

with

pocore_foundation__person__group__month_end as (select * from {{ ref('pocore_foundation__person__group__month_end') }}),

pocore_foundation__person__month_end as (select * from {{ ref('pocore_foundation__person__month_end') }}),

-- One row per group x person x month-end (the anchor date), with that person's outcomes
-- over every window: did they succeed on each KPI (0/1), what they gave (capped and
-- uncapped), and whether the window has fully passed.
members_with_outcomes as (

    select
        pocore_foundation__person__group__month_end.group_id,
        {%- for c in desc_cols %}
        pocore_foundation__person__group__month_end.{{ c }},
        {%- endfor %}
        pocore_foundation__person__month_end.person_id,
        pocore_foundation__person__month_end.month_end_date as anchor_date,
        {%- for w in windows %}
        {%- for k in measure_ids if w in pocore_engine_config__kpi_windows(k) %}
        pocore_foundation__person__month_end.{{ k }}_{{ w }}d,
        {%- endfor %}
        pocore_foundation__person__month_end.revenue_{{ w }}d,
        pocore_foundation__person__month_end.revenue_uncapped_{{ w }}d,
        pocore_foundation__person__month_end.is_complete_{{ w }}d{{ ',' if not loop.last }}
        {%- endfor %}
    from pocore_foundation__person__group__month_end
    inner join pocore_foundation__person__month_end
        on  pocore_foundation__person__month_end.person_id      = pocore_foundation__person__group__month_end.person_id
        and pocore_foundation__person__month_end.month_end_date = pocore_foundation__person__group__month_end.month_end_date

),

-- One WIDE row per group x anchor date: group size (n) and, for every window, each KPI's
-- rate and revenue gap, plus the revenue mean / variance. Reshaped to long below.
group_anchor_totals as (

    select
        group_id,
        {%- for c in desc_cols %}
        {{ c }},
        {%- endfor %}
        anchor_date,
        count(*) as n,
        {%- for w in windows %}
        {%- for k in measure_ids if w in pocore_engine_config__kpi_windows(k) %}
        -- rate = average of a 0/1 flag = share of the group who succeeded
        avg(cast({{ k }}_{{ w }}d as {{ float_type }}))                                       as {{ k }}_{{ w }}d_rate,
        -- revenue gap = avg revenue of those who succeeded - avg revenue of those who didn't.
        -- avg() over a CASE with no ELSE only averages the matching people.
        avg(case when {{ k }}_{{ w }}d = 1 then cast(revenue_{{ w }}d as {{ float_type }}) end)
            - coalesce(avg(case when {{ k }}_{{ w }}d = 0 then cast(revenue_{{ w }}d as {{ float_type }}) end), 0)
                                                                                           as {{ k }}_{{ w }}d_revenue_gap,
        {%- endfor %}
        avg(cast(revenue_{{ w }}d as {{ float_type }}))          as revenue_{{ w }}d_mean,
        var_samp(cast(revenue_{{ w }}d as {{ float_type }}))     as revenue_{{ w }}d_var,
        avg(cast(revenue_uncapped_{{ w }}d as {{ float_type }})) as revenue_uncapped_{{ w }}d_mean,
        -- completeness depends only on the anchor date and as_of, so it is the same for
        -- every person; max() just carries it through the group by
        max(case when is_complete_{{ w }}d then 1 else 0 end)    as complete_{{ w }}d
        {%- if not loop.last %},{% endif %}
        {%- endfor %}
    from members_with_outcomes
    group by group_id, {{ desc_cols | join(', ') }}, anchor_date

)

{#-
  Reshape wide -> long: for each window, one SELECT per rate KPI that has that window, then
  one SELECT for revenue_per_donor, all glued together with UNION ALL.
-#}
{% for w in windows %}
{%- for k in measure_ids if w in pocore_engine_config__kpi_windows(k) %}
-- {{ k }} over {{ w }} days (a rate)
select
    group_id, {{ desc_cols | join(', ') }},
    '{{ k }}'                                                       as kpi_id,
    'rate'                                                          as metric_type,
    {{ w }}                                                         as outcome_window_days,
    anchor_date,
    n,
    {{ k }}_{{ w }}d_rate                                           as value,
    {{ k }}_{{ w }}d_rate * (1 - {{ k }}_{{ w }}d_rate)             as variance,
    cast(null as {{ float_type }})                                  as value_uncapped,
    {{ k }}_{{ w }}d_revenue_gap                                    as revenue_gap_per_success,
    cast({{ dbt.dateadd('day', w, 'anchor_date') }} as date)        as window_end,
    (complete_{{ w }}d = 1)                                         as is_window_complete
from group_anchor_totals

union all
{% endfor %}
-- revenue_per_donor over {{ w }} days (a mean)
select
    group_id, {{ desc_cols | join(', ') }},
    'revenue_per_donor'                                             as kpi_id,
    'mean'                                                          as metric_type,
    {{ w }}                                                         as outcome_window_days,
    anchor_date,
    n,
    revenue_{{ w }}d_mean                                           as value,
    -- var_samp is null for a one-person group: treat as no spread
    coalesce(revenue_{{ w }}d_var, 0)                               as variance,
    revenue_uncapped_{{ w }}d_mean                                  as value_uncapped,
    cast(null as {{ float_type }})                                  as revenue_gap_per_success,
    cast({{ dbt.dateadd('day', w, 'anchor_date') }} as date)        as window_end,
    (complete_{{ w }}d = 1)                                         as is_window_complete
from group_anchor_totals
{% if not loop.last %}
union all
{% endif %}
{% endfor %}
