{{ config(enabled=po_core.pocore_client_config__module_enabled('insights')) }}

-- Every lifecycle stage the engine produces has a label in pocore_engine_config__lifecycle_stages, so segment
-- labels never show a raw id. Zero rows = pass.

{%- set stage_ids = po_core.pocore_engine_config__lifecycle_stages() | map(attribute='id') | list %}

-- every stage the snapshot produces has a label
select distinct lifecycle_stage as item, 'stage has no label in pocore_engine_config__lifecycle_stages' as problem
from {{ ref('pocore__snapshot__person_month_end') }}
where lifecycle_stage not in ({% for id in stage_ids %}'{{ id }}'{% if not loop.last %}, {% endif %}{% endfor %})

