{{ config(enabled=po_core.pocore_client_config__module_enabled('insights')) }}

-- v0.3.6: the engine's single lists (pocore_engine_config__lifecycle_stages, pocore_engine_config__measures, read
-- by the report through pocore_report__settings) cover everything the engine actually produces, so the report
-- never shows a raw id or an unworded measure. Zero rows = pass.

{%- set stage_ids = po_core.pocore_engine_config__lifecycle_stages() | map(attribute='id') | list %}
{%- set measures = po_core.pocore_engine_config__measures() %}

-- every stage the snapshot produces has a label
select distinct lifecycle_stage as item, 'stage has no label in pocore_engine_config__lifecycle_stages' as problem
from {{ ref('pocore_foundation__person__month_end') }}
where lifecycle_stage not in ({% for id in stage_ids %}'{{ id }}'{% if not loop.last %}, {% endif %}{% endfor %})

union all
-- every group's measure is in the measures list
select distinct primary_kpi, 'primary_kpi missing from pocore_engine_config__measures'
from {{ ref('pocore_foundation__group') }}
where primary_kpi not in ({% for m in measures %}'{{ m.id }}'{% if not loop.last %}, {% endif %}{% endfor %})

-- each measure is worded, and adds_up is right for the ones we know
{%- for m in measures if ('{days}' not in m.phrase) or not m.name
                           or (m.id in ['gave', 'started_monthly'] and not m.adds_up) or (m.id == 'retained' and m.adds_up) %}
union all
select '{{ m.id }}', 'measure wording or adds_up wrong'
{%- endfor %}
