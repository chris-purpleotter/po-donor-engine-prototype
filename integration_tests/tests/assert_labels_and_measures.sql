{{ config(enabled=po_core.pocore_client_config__module_enabled('insights')) }}

-- v0.3.6: the engine's single lists (pocore_engine_config__lifecycle_stages, pocore_engine_config__measures, read
-- by the report through pocore_report__settings) cover everything the engine actually produces, so the report
-- never shows a raw id or an unworded measure. Zero rows = pass.

{%- set stage_ids = po_core.pocore_engine_config__lifecycle_stages() | map(attribute='id') | list %}
{%- set measures = po_core.pocore_engine_config__measures() %}

-- every stage the snapshot produces has a label
select distinct lifecycle_stage as item, 'stage has no label in pocore_engine_config__lifecycle_stages' as problem
from {{ ref('pocore__snapshot__person_month_end') }}
where lifecycle_stage not in ({% for id in stage_ids %}'{{ id }}'{% if not loop.last %}, {% endif %}{% endfor %})


-- (a segment's primary_kpi, in its saved query's config.meta, is checked by pocore-insights planning.py)
-- each measure is worded with its window
{%- for m in measures if '{days}' not in m.phrase %}
union all
select '{{ m.id }}', 'measure wording has no {days}'
{%- endfor %}
