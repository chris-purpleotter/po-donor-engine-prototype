{{ config(materialized='view') }}
-- Your foundation: po_core's pocore__cohort__person_sustainer_month, unchanged. Copied from po_core's integration_reference/.
-- Change config (materialization, schema, tags) if you like; never the SQL: the YAML beside it describes the
-- engine's table column for column, so this must stay a plain select *
select * from {{ ref('pocore__cohort__person_sustainer_month') }}
