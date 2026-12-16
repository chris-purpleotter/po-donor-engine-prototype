{{ config(materialized='view') }}
-- Your foundation: po_core's pocore__touch, unchanged. Copied from po_core's integration_reference/ ONLY when you
-- set touches_model (pocore__touch isn't built without it). Change config if you like; never the SQL.
select * from {{ ref('pocore__touch') }}
