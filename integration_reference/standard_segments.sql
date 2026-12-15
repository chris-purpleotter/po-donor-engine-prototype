{{ config(materialized='table') }}
{#
  standard_segments: po_core's standard segments as columns, one row per person x month-end.
  Copied from po_core's integration_reference/: replace it whole when the reference changes, never edit it. Your own
  segments go in your own model (client_segments), which can start from is_segment_population below.

  A segment is a true / false column: was this person in the segment at this month-end? MetricFlow filters on it
  (where Dimension('person_month__is_std_lapsed_v1') = true), SQL users read it, and the report's saved queries
  (_foundation__segments.yml) point at it.

  Built only from facts AS OF the month-end (lifecycle stage, who the person is). Never from the outcome columns of
  foundation__person__month_end (gave_90d, revenue_90d, ...): those happen after the month-end.
#}

with

month_ends as (select * from {{ ref('foundation__person__month_end') }}),

people as (select * from {{ ref('foundation__person') }}),

-- who every segment starts from: individuals who aren't deceased
population as (

    select
        month_ends.person_id,
        month_ends.month_end_date,
        month_ends.lifecycle_stage,
        (people.person_type = 'individual' and not people.is_deceased)       as is_segment_population
    from month_ends
    inner join people
        on people.person_id = month_ends.person_id

)

select
    person_id,
    month_end_date,
    is_segment_population,
    is_segment_population and lifecycle_stage = 'prospect'      as is_std_prospect_v1,
    is_segment_population and lifecycle_stage = 'new'           as is_std_new_v1,
    is_segment_population and lifecycle_stage = 'active'        as is_std_active_v1,
    is_segment_population and lifecycle_stage = 'lapsed'        as is_std_lapsed_v1,
    is_segment_population and lifecycle_stage = 'deep_lapsed'   as is_std_deep_lapsed_v1,
    is_segment_population and lifecycle_stage = 'sustainer'     as is_std_sustainer_v1
from population
