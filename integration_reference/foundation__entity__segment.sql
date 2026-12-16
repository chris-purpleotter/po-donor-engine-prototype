{{ config(materialized='table') }}
-- Test planning per segment, from po_core's macro. Copied from po_core's integration_reference/; never change the SQL.
{{ po_core.pocore_sql__segment_planning(
    month_ends=ref('foundation__snapshot__person_month_end'),
    client_segments=ref('client_segments'),
    people=ref('foundation__entity__person')) }}
