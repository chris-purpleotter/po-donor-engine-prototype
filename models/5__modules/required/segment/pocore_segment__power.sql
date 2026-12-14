{#
  pocore_segment__power — what an experiment on each segment could detect if launched now
  (SPEC §3.2). INTERNAL statistics: the full grid the certified tables read from
  (pocore__segment via pocore_sql__segment_summary, and pocore__segment__test_option).

  ONE ROW = one segment x KPI x outcome window x baseline lookback x holdout %.
  Reads pocore_segment__baselines__month (one row per segment x KPI x window x anchor month-end).
  A "series" below = one segment x KPI x window: the run of anchor month-ends we pool over.

  Baselines: "what rate should we expect from the control segment?"
    n_eligible         segment size at the latest anchor (the as_of month-end)
    baseline_value     pooled over the most recent N COMPLETE anchors (N = the lookback),
                       weighting each month by its segment size: sum(value*n) / sum(n)
    baseline_recent    the same, over only the last few complete anchors
                       (baseline_recent_anchors): "today's normal"
    baseline_same_season  pooled over the complete anchors 11-13 months before as_of: the
                       same season last year. A test launched now runs through the same months,
                       so this is the best guess at the control segment's rate (year-end giving
                       makes "recent" misleading every autumn).
    baseline_planning  same-season if available, else recent (planning_basis says which).
                       mde_abs_planning / is_testable / the certified planning numbers use it.
    baseline_variance  pooled from each anchor's mean and variance (see `pooled_by_lookback`).
    revenue_gap_recent rate KPIs: revenue_gap_per_success pooled over the recent anchors
                       (what one extra success has been worth); null for mean KPIs

  Detectable lift (MDE, "minimum detectable effect"), in plain words: the smallest true
  improvement a test of this size would catch with probability `power` (default 80%) while
  wrongly "finding" an effect no more than `alpha` of the time (default 5%, two-sided):
      mde_abs = (z_{1-alpha/2} + z_{power}) * sqrt(variance * (1/n_treatment + 1/n_holdout))
  sqrt(...) is the standard error of the difference between the treated and held-out
  segments' rates (or means); the z's turn alpha and power into "how many standard errors".
  Bigger segments and holdouts closer to 50% shrink it.
    mde_abs            vs the pooled baseline
    mde_abs_recent     vs today's normal (use this when is_unstable)
    mde_abs_planning   vs the planning baseline (what the certified tables show)
    mde_relative*      the same as a fraction of the matching baseline (+0.10 = +10%)
    is_testable        mde_relative_planning is no bigger than max_plausible_relative_lift;
                       otherwise a test will almost certainly come back inconclusive

  Jinja names below: lb = a baseline lookback (months), h = a holdout %.
#}

{%- set segment_settings = pocore_client_config__module('segment') -%}
{%- set alpha = segment_settings.alpha | float -%}
{%- set power = segment_settings.power | float -%}
{#- z_{1-alpha/2} + z_{power}: e.g. 1.96 + 0.84 = 2.80 for alpha 0.05, power 0.8 -#}
{%- set z_total = pocore_helpers__z(1 - alpha / 2) + pocore_helpers__z(power) -%}
{%- set holdouts = segment_settings.holdout_grid -%}
{%- set lookbacks = segment_settings.baseline_lookback_months -%}
{%- set recent_anchors = segment_settings.baseline_recent_anchors | int -%}
{%- set instability_threshold = segment_settings.baseline_instability_threshold | float -%}
{%- set max_lift = segment_settings.max_plausible_relative_lift | float -%}
{%- set float_type = dbt.type_float() -%}
{#- The keys that identify one baseline series: a segment x KPI x window. -#}
{%- set keys = ['segment_id', 'kpi_id', 'outcome_window_days'] -%}
{%- set desc_cols = ['segment_label', 'segment_source'] -%}

with

pocore_segment__baselines__month as (select * from {{ ref('pocore_segment__baselines__month') }}),

baselines as (

    select * from pocore_segment__baselines__month

),

-- Size today = n at the LATEST month-end (as_of's), for every series; 0 when the segment
-- has nobody now. Using each series' own latest anchor instead would show a stale size for
-- a segment that has since emptied. Window completeness doesn't matter for size.
latest_anchor as (
    select max(anchor_date) as latest_anchor_date from baselines
),

-- Every series that has ever existed, with its descriptive columns.
series as (
    select
        {{ keys | join(', ') }},
        {%- for c in desc_cols %}
        max({{ c }})        as {{ c }},
        {%- endfor %}
        max(metric_type)    as metric_type
    from baselines
    group by {{ keys | join(', ') }}
),

eligible as (

    select
        series.*,
        latest_anchor.latest_anchor_date,
        coalesce(baselines.n, 0)    as n_eligible
    from series
    cross join latest_anchor
    left join baselines
        on {% for k in keys %}baselines.{{ k }} = series.{{ k }} and {% endfor %}baselines.anchor_date = latest_anchor.latest_anchor_date

),

-- Only COMPLETE anchors (the whole outcome window has passed), numbered most recent first
-- within each series. All the baselines below pool from these.
complete_anchors_ranked as (

    select
        baselines.*,
        row_number() over (partition by {{ keys | join(', ') }} order by anchor_date desc) as recency_rank
    from baselines
    where baselines.is_window_complete

),

-- Pooled baseline over the last `lb` complete anchors, one block per configured lookback.
-- Pooled variance = (average of each person's squared outcome) - (pooled mean)^2, where an
-- anchor's average squared outcome is its variance + its mean^2. Weighted by n, so this is
-- the variance you'd get from stacking all those month-ends' people together. (For rates,
-- variance = p(1-p) makes this exact; for revenue it uses each month's sample variance,
-- so it is a close approximation.)
pooled_by_lookback as (
    {% for lb in lookbacks %}
    select
        {{ keys | join(', ') }},
        {{ lb }}                                                    as baseline_lookback_months,
        count(*)                                                    as anchors_used,
        min(value)                                                  as baseline_min,
        max(value)                                                  as baseline_max,
        sum(value * n) / sum(n)                                     as baseline_value,
        sum(n * (variance + value * value)) / sum(n)
            - (sum(value * n) / sum(n)) * (sum(value * n) / sum(n)) as baseline_variance
    from complete_anchors_ranked
    where recency_rank <= {{ lb }}
    group by {{ keys | join(', ') }}
    {% if not loop.last %}union all{% endif %}
    {% endfor %}
),

-- Same season last year: complete anchors whose month is 11-13 months before as_of's month
-- (three month-ends centred on "a year ago"). Same pooling as above.
same_season_last_year as (

    select
        {{ keys | join(', ') }},
        sum(value * n) / sum(n)                                     as baseline_same_season,
        sum(n * (variance + value * value)) / sum(n)
            - (sum(value * n) / sum(n)) * (sum(value * n) / sum(n)) as baseline_same_season_variance
    from complete_anchors_ranked
    where cast({{ dbt.date_trunc('month', 'anchor_date') }} as date)
          between cast({{ dbt.dateadd('month', -13, dbt.date_trunc('month', pocore_client_config__as_of_date())) }} as date)
              and cast({{ dbt.dateadd('month', -11, dbt.date_trunc('month', pocore_client_config__as_of_date())) }} as date)
    group by {{ keys | join(', ') }}

),

-- "Today's normal": pooled over only the most recent few complete anchors. Same pooling as
-- above. revenue_gap_recent is n-weighted over the anchors that have a gap (rate KPIs).
recent as (

    select
        {{ keys | join(', ') }},
        sum(value * n) / sum(n)                                     as baseline_recent,
        sum(n * (variance + value * value)) / sum(n)
            - (sum(value * n) / sum(n)) * (sum(value * n) / sum(n)) as baseline_recent_variance,
        sum(revenue_gap_per_success * n)
            / nullif(sum(case when revenue_gap_per_success is not null then n end), 0) as revenue_gap_recent
    from complete_anchors_ranked
    where recency_rank <= {{ recent_anchors }}
    group by {{ keys | join(', ') }}

),

-- Every lookback for every series, so a segment with NO complete history yet (a new custom
-- segment) still gets rows: its size, with empty rates, instead of vanishing.
lookback_list as (
    {% for lb in lookbacks %}
    select {{ lb }} as baseline_lookback_months {% if not loop.last %}union all{% endif %}
    {% endfor %}
),

holdout_list as (
    {% for h in holdouts %}
    select {{ h }} as holdout_pct {% if not loop.last %}union all{% endif %}
    {% endfor %}
),

-- The output grid: every series x lookback x holdout %, with its baselines, stability flags,
-- variances (negative rounding noise clamped to 0) and the treated / held-out segment sizes.
sized as (

    select
        eligible.segment_id, {% for c in desc_cols %}eligible.{{ c }}, {% endfor %}
        eligible.kpi_id, eligible.metric_type, eligible.outcome_window_days,
        lookback_list.baseline_lookback_months,
        holdout_list.holdout_pct,
        eligible.latest_anchor_date,
        eligible.n_eligible,
        coalesce(pooled_by_lookback.anchors_used, 0)                                          as anchors_used,
        (coalesce(pooled_by_lookback.anchors_used, 0) < lookback_list.baseline_lookback_months) as is_short_history,
        pooled_by_lookback.baseline_value,
        recent.baseline_recent,
        recent.revenue_gap_recent,
        same_season_last_year.baseline_same_season,
        coalesce(same_season_last_year.baseline_same_season, recent.baseline_recent)          as baseline_planning,
        case when same_season_last_year.baseline_same_season is not null then 'same_season'
             when recent.baseline_recent is not null then 'recent' end                        as planning_basis,
        pooled_by_lookback.baseline_min,
        pooled_by_lookback.baseline_max,
        -- Unstable = today's normal differs from the pooled history by more than
        -- instability_threshold (relative), or the best month is more than double the worst.
        -- Plan against baseline_recent when this is true.
        coalesce(
            (pooled_by_lookback.baseline_value > 0
                and abs(recent.baseline_recent - pooled_by_lookback.baseline_value) / pooled_by_lookback.baseline_value > {{ instability_threshold }})
            or (pooled_by_lookback.baseline_min > 0 and pooled_by_lookback.baseline_max / pooled_by_lookback.baseline_min > 2),
            false)                                                                            as is_unstable,
        case when pooled_by_lookback.baseline_variance < 0 then 0 else pooled_by_lookback.baseline_variance end as baseline_variance,
        case when recent.baseline_recent_variance < 0 then 0 else recent.baseline_recent_variance end           as baseline_recent_variance,
        -- the variance that goes with baseline_planning: same-season if there is one, else recent
        {{ pocore_helpers__clamp("coalesce(case when same_season_last_year.baseline_same_season is not null
                               then same_season_last_year.baseline_same_season_variance end,
                          recent.baseline_recent_variance)", low=0) }}                        as baseline_planning_variance,
        cast(eligible.n_eligible as {{ float_type }}) * holdout_list.holdout_pct / 100         as n_holdout,
        cast(eligible.n_eligible as {{ float_type }}) * (100 - holdout_list.holdout_pct) / 100 as n_treatment
    from eligible
    cross join lookback_list
    left join pooled_by_lookback
        on {% for k in keys %}pooled_by_lookback.{{ k }} = eligible.{{ k }} and {% endfor %}pooled_by_lookback.baseline_lookback_months = lookback_list.baseline_lookback_months
    left join recent
        on {% for k in keys %}recent.{{ k }} = eligible.{{ k }}{% if not loop.last %} and {% endif %}{% endfor %}
    left join same_season_last_year
        on {% for k in keys %}same_season_last_year.{{ k }} = eligible.{{ k }}{% if not loop.last %} and {% endif %}{% endfor %}
    cross join holdout_list

),

-- The detectable lift (absolute) against each baseline. Null when either arm would have
-- fewer than one person.
with_mde as (

    select
        sized.*,
        case when n_holdout >= 1 and n_treatment >= 1
             then {{ z_total }} * sqrt(baseline_variance * (1 / n_treatment + 1 / n_holdout)) end          as mde_abs,
        case when n_holdout >= 1 and n_treatment >= 1
             then {{ z_total }} * sqrt(baseline_recent_variance * (1 / n_treatment + 1 / n_holdout)) end   as mde_abs_recent,
        case when n_holdout >= 1 and n_treatment >= 1
             then {{ z_total }} * sqrt(baseline_planning_variance * (1 / n_treatment + 1 / n_holdout)) end as mde_abs_planning
    from sized

)

select
    segment_id, {{ desc_cols | join(', ') }},
    kpi_id, metric_type, outcome_window_days,
    baseline_lookback_months, holdout_pct,
    latest_anchor_date, n_eligible, n_treatment, n_holdout,
    anchors_used, is_short_history,
    baseline_value, baseline_recent, baseline_same_season, baseline_planning, planning_basis,
    baseline_min, baseline_max, is_unstable,
    baseline_variance,
    revenue_gap_recent,
    {{ alpha }}                                                             as alpha,
    {{ power }}                                                             as power,
    mde_abs,
    case when baseline_value > 0 then mde_abs / baseline_value end          as mde_relative,
    mde_abs_recent,
    case when baseline_recent > 0 then mde_abs_recent / baseline_recent end as mde_relative_recent,
    mde_abs_planning,
    case when baseline_planning > 0 then mde_abs_planning / baseline_planning end as mde_relative_planning,
    -- detectable relative lift is within what's plausible (false when it can't be computed)
    coalesce(
        baseline_planning > 0 and mde_abs_planning / baseline_planning <= {{ max_lift }},
        false)                                                              as is_testable,
    -- when this row's outcome window would end if the test started at as_of
    cast({{ dbt.dateadd('day', 'outcome_window_days', pocore_client_config__as_of_date()) }} as date) as readout_date_if_launched_now
from with_mde
