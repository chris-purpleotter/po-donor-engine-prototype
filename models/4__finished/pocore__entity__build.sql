{{ config(materialized='table') }}
-- One row: the settings this build ran with, for the report and anyone checking a number by hand.
{%- set insights = pocore_client_config__insights_settings() %}

select
    {{ pocore_client_config__as_of_date() }}                                          as as_of_date,
    {{ pocore_helpers__string_literal(pocore_engine_config__version()) }}             as engine_version,
    {{ var('fiscal_year_start_month') | int }}                                        as fiscal_year_start_month,
    {{ var('revenue_cap') | float }}                                                  as revenue_cap,
    {{ insights.window_days | int }}                                                  as window_days,
    {{ insights.holdout_pct | float }}                                                as holdout_pct,
    {{ insights.min_group_size | int }}                                               as min_group_size,
    {{ pocore_client_config__test_z() }}                                              as test_z,
    {{ insights.max_plausible_relative_lift | float }}                                as max_plausible_relative_lift,
    {{ insights.baseline_recent_anchors | int }}                                      as baseline_recent_anchors,
    {{ insights.baseline_typical_months | int }}                                      as baseline_typical_months,
    {{ insights.baseline_instability_threshold | float }}                             as baseline_instability_threshold
