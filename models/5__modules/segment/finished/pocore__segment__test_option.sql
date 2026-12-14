{#
  pocore__segment__test_option — ONE ROW PER SEGMENT x TEST OPTION (outcome window x holdout %),
  whole segments.
  "If we tested something on this segment now, measured over this window, holding out
  this share: what could we detect, and when would we know?" Each row is one option to
  compare; nothing here should be added up.

  A thin, renamed slice of pocore_segment__power:
    - only each segment's primary KPI (one of pocore_engine_config__measures(); 'gave' unless
      the segment sets primary_kpi), but EVERY window and EVERY holdout % (unlike pocore__segment,
      which shows just the primary window at summary_holdout_pct)
    - only the first configured baseline lookback (baseline_lookback_months[0], default 12)
  The detectable lift is against the planning baseline (same season last year, else recent).
#}

{#- the default lookback: the first in the list -#}
{%- set lookback = pocore_client_config__module('segment').baseline_lookback_months[0] -%}

with

pocore_segment__power as (select * from {{ ref('pocore_segment__power') }}),

-- Each configured segment's primary KPI, as SQL rows written out at compile time.
primary_kpis as (
    {% for segment in pocore_client_config__all_segments() %}
    select '{{ segment.id }}' as segment_id, '{{ segment.primary_kpi }}' as primary_kpi
    {% if not loop.last %}union all{% endif %}
    {% endfor %}
)

select
    pocore_segment__power.segment_id,
    pocore_segment__power.segment_label,
    pocore_segment__power.segment_source,
    pocore_segment__power.latest_anchor_date                          as month_end_date,
    pocore_segment__power.kpi_id                                      as primary_kpi,
    pocore_segment__power.outcome_window_days,
    pocore_segment__power.holdout_pct,
    pocore_segment__power.n_eligible                                  as people_in_segment,
    round(pocore_segment__power.n_holdout)                            as people_held_out,
    round(pocore_segment__power.n_treatment)                          as people_treated,
    pocore_segment__power.baseline_recent                             as rate_recent,
    pocore_segment__power.baseline_value                              as rate_typical,
    pocore_segment__power.baseline_same_season                        as rate_same_season,
    pocore_segment__power.planning_basis,
    pocore_segment__power.is_unstable,
    pocore_segment__power.mde_abs_planning                            as detectable_lift,
    pocore_segment__power.mde_relative_planning                       as detectable_lift_relative,
    pocore_segment__power.is_testable,
    pocore_segment__power.readout_date_if_launched_now                as readable_by
from pocore_segment__power
inner join primary_kpis
    on  primary_kpis.segment_id  = pocore_segment__power.segment_id
    and primary_kpis.primary_kpi = pocore_segment__power.kpi_id
where pocore_segment__power.baseline_lookback_months = {{ lookback }}
