{{ config(materialized='view') }}
-- Your foundation: po_core's pocore__person__segment__month_end, unchanged. Copied from po_core's integration_reference/.
-- Change config (materialization, schema, tags) if you like; never the SQL: the YAML beside it describes the
-- engine's table, and the report checks that this is still a plain select *.
select * from {{ ref('pocore__person__segment__month_end') }}
