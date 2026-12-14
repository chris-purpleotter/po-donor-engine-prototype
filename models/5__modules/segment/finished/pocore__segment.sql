{#
  pocore__segment — ONE ROW PER SEGMENT, as of the latest month-end.
  Our opinion on where to focus: how many people are in each segment now, how they normally
  do on the segment's primary KPI, whether a test is worth running, and what a lift is worth.

  Reads only pocore_segment__power (the full test-planning grid, built from pocore_segment__baselines__month, i.e.
  segment membership joined to pocore__person__month_end outcomes).

  Which row of the grid is a segment's headline:
    - the segment's PRIMARY KPI and PRIMARY window (set per segment as primary_kpi / primary_window_days;
      'gave' for most segments, 'retained' for sustainers)
    - the first baseline lookback (baseline_lookback_months[0]) and the summary_holdout_pct holdout

  Value (observational, approximate: sizing figures, not forecasts):
    revenue_per_extra_donor   what one extra success has been worth over the window
                              (revenue among donors who succeeded minus among those who didn't)
    value_per_point           people x 1 percentage point x revenue_per_extra_donor: what each
                              +1 point on the KPI is worth. The headline: grows with segment
                              size and doesn't depend on test design.
    extra_donors_at_detectable_lift  people x detectable_lift: extra successes if the rate rose
                              by exactly the smallest provable lift
    value_of_detectable_lift  that x revenue_per_extra_donor. Shrinks as tests get more
                              sensitive, so it's a floor for test planning, NOT a ranking of
                              where the money is.
  revenue_per_person_recent comes from the revenue_per_donor rows of the grid (same window).
#}

{%- set lookback = pocore_client_config__module('segment').baseline_lookback_months[0] -%}
{%- set holdout = pocore_client_config__module('segment').summary_holdout_pct -%}
{%- set windows = pocore_engine_config__kpi_windows() -%}
{%- set segments = pocore_client_config__all_segments() -%}

{#- Validate at compile time: the summary holdout must be in the grid, and each segment's
    primary window must be one its primary KPI has (retained has no 30-day window). -#}
{%- if holdout not in pocore_client_config__module('segment').holdout_grid -%}
    {{ exceptions.raise_compiler_error("po_core: summary_holdout_pct " ~ holdout ~ " must be one of holdout_grid " ~ pocore_client_config__module('segment').holdout_grid) }}
{%- endif -%}
{%- for segment in segments -%}
    {%- set allowed = pocore_engine_config__kpi_windows('retained') if segment.primary_kpi == 'retained' else windows -%}
    {%- if segment.primary_window_days not in allowed -%}
        {{ exceptions.raise_compiler_error("po_core: segment " ~ segment.id ~ " primary_window_days " ~ segment.primary_window_days ~ " must be one of " ~ allowed ~ " for KPI " ~ segment.primary_kpi) }}
    {%- endif -%}
{%- endfor -%}

-- Each segment's primary KPI and window, one row per segment (from its config; written out at compile time).
with primary_choices as (
    {%- for segment in segments %}
    select '{{ segment.id }}' as segment_id, {{ segment.primary_window_days }} as primary_window_days, '{{ segment.primary_kpi }}' as primary_kpi
    {%- if not loop.last %}
    union all
    {%- endif %}
    {%- endfor %}
),

-- The grid at the summary settings: one lookback, one holdout.
power as (

    select *
    from {{ ref('pocore_segment__power') }}
    where baseline_lookback_months = {{ lookback }}
      and holdout_pct = {{ holdout }}

),

-- One row per segment: its primary KPI at its primary window.
headline as (
    select power.*
    from power
    inner join primary_choices
        on  primary_choices.segment_id            = power.segment_id
        and primary_choices.primary_window_days = power.outcome_window_days
        and primary_choices.primary_kpi         = power.kpi_id
),

-- Recent revenue per person, for every segment x window (joined to the headline's window).
revenue as (
    select segment_id, outcome_window_days, baseline_recent as revenue_recent
    from power
    where kpi_id = 'revenue_per_donor'
)

select
    headline.segment_id,
    headline.segment_label,
    headline.segment_source,
    headline.latest_anchor_date                                as month_end_date,
    headline.n_eligible                                        as people_in_segment,
    headline.kpi_id                                            as primary_kpi,
    headline.outcome_window_days,
    headline.baseline_recent                                   as rate_recent,
    headline.baseline_value                                    as rate_typical,
    headline.baseline_same_season                              as rate_same_season,
    headline.planning_basis,
    headline.is_unstable,
    revenue.revenue_recent                                     as revenue_per_person_recent,
    {{ holdout }}                                              as holdout_pct,
    headline.mde_abs_planning                                  as detectable_lift,
    headline.mde_relative_planning                             as detectable_lift_relative,
    headline.is_testable,
    headline.readout_date_if_launched_now                      as readable_by,
    headline.revenue_gap_recent                                as revenue_per_extra_donor,
    -- value figures: see the header
    headline.n_eligible * 0.01 * headline.revenue_gap_recent                      as value_per_point,
    headline.n_eligible * headline.mde_abs_planning                               as extra_donors_at_detectable_lift,
    headline.n_eligible * headline.mde_abs_planning * headline.revenue_gap_recent as value_of_detectable_lift
from headline
left join revenue
    on  revenue.segment_id            = headline.segment_id
    and revenue.outcome_window_days = headline.outcome_window_days
