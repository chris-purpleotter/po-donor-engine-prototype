{{ config(materialized='table') }}
-- Test planning, one row per segment: the standard segments and the client's client_segments columns
-- (pocore_sql__segment_planning).
{{ pocore_sql__segment_planning(
    month_ends=ref('pocore__snapshot__person_month_end'),
    client_segments=ref('client_segments')) }}
