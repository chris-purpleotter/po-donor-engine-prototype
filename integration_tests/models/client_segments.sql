{{ config(materialized='table') }}
{#
  client_segments: this test client's own segments as columns, one row per person x month-end, the way a client
  adds theirs (po_core's standard ones are is_std_*_v1 on foundation__snapshot__person_month_end). Each segment =
  people.is_segment_population and its rule, using facts as of the month-end only (never gave_90d, revenue_90d ...:
  those happen after the month-end). Hand-worked in tests/assert_segment_membership_2026_09_30.sql.
#}

with

month_ends as (select * from {{ ref('foundation__snapshot__person_month_end') }}),

people as (select * from {{ ref('foundation__entity__person') }})

select
    month_ends.person_id,
    month_ends.month_end_date,
    people.is_segment_population
        and month_ends.lifecycle_stage = 'lapsed' and month_ends.net_giving_lifetime >= 100     as is_cust_lapsed_100_v1,
    people.is_segment_population and coalesce(people.is_board_member, false)                   as is_cust_board_v1,
    people.is_segment_population and month_ends.lifecycle_stage <> 'sustainer'                        as is_cust_could_go_monthly_v1,
    people.is_segment_population and month_ends.largest_gift_lifetime >= 100                   as is_cust_big_gift_v1,
    people.is_segment_population and month_ends.gift_count_lifetime > 0                        as is_cust_givers_v1,
    people.is_segment_population
        and month_ends.gift_count_lifetime > 0 and people.acquisition_channel = 'Web'          as is_cust_givers_web_v1
from month_ends
inner join people
    on people.person_id = month_ends.person_id
