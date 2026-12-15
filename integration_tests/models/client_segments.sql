{{ config(materialized='table') }}
{#
  client_segments: this test client's own segments as columns, one row per person x month-end, the way a client
  adds theirs (po_core's standard ones are in standard_segments). Each segment = is_segment_population and its rule,
  using facts as of the month-end only (never gave_90d, revenue_90d ...: those happen after the month-end).
  The same segments as module__segment.segments in dbt_project.yml, so the two can be checked against each other.
#}

with

standard_segments as (select * from {{ ref('standard_segments') }}),

month_ends as (select * from {{ ref('foundation__person__month_end') }}),

people as (select * from {{ ref('foundation__person') }})

select
    standard_segments.person_id,
    standard_segments.month_end_date,
    standard_segments.is_segment_population
        and month_ends.lifecycle_stage = 'lapsed' and month_ends.net_giving_lifetime >= 100     as is_cust_lapsed_100_v1,
    standard_segments.is_segment_population and coalesce(people.is_board_member, false)        as is_cust_board_v1,
    standard_segments.is_segment_population and not month_ends.is_recurring_active             as is_cust_could_go_monthly_v1,
    standard_segments.is_segment_population and month_ends.largest_gift_lifetime >= 100        as is_cust_big_gift_v1,
    standard_segments.is_segment_population and month_ends.gift_count_lifetime > 0             as is_cust_givers_v1,
    standard_segments.is_segment_population
        and month_ends.gift_count_lifetime > 0 and people.acquisition_channel = 'Web'          as is_cust_givers_web_v1
from standard_segments
inner join month_ends
    on  month_ends.person_id = standard_segments.person_id
    and month_ends.month_end_date = standard_segments.month_end_date
inner join people
    on people.person_id = standard_segments.person_id
