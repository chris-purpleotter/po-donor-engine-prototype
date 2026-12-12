{{ config(enabled=pocore_client_config__module_enabled('insights')) }}

-- "Start from" must show exactly the group (v0.19.0): for every group with boxes in the report, its people
-- now (pocore_foundation__group) equal the report's count when those boxes are ticked (the cube's 'now' rows).
-- Returns the groups that disagree. Zero rows = pass.
-- Groups and their boxes come from pocore_client_config__group_boxes() (only groups whose box
-- dimensions are all report dimensions). With none, the test selects nothing and passes.

{%- set groups = pocore_client_config__group_boxes() %}

{%- if groups | length == 0 %}
select 1 as group_id where 1 = 0
{%- else %}
with cube_now as (select * from {{ ref('pocore_export__insights_cube') }} where period = 'now'),

group_counts as (select group_id, people_in_group from {{ ref('pocore_foundation__group') }}),

-- One row per group: the cube's 'now' people summed over the ticked boxes. The where clause
-- compiles to e.g.  lifecycle_stage in ('Lapsed') and lifetime_giving_band in ('$100 - $249', ...)
-- (values inside one dimension are OR'd by `in`; dimensions are AND'd).
from_boxes as (
    {%- for g in groups %}
    select {{ pocore_helpers__string_literal(g.group_id) }} as group_id, coalesce(sum(people), 0) as people
    from cube_now
    where {% for b in g.boxes %}{{ b.dimension }} in ({% for v in b['values'] %}{{ pocore_helpers__string_literal(v) }}{% if not loop.last %}, {% endif %}{% endfor %}){% if not loop.last %} and {% endif %}{% endfor %}
    {%- if not loop.last %}
    union all
    {%- endif %}
    {%- endfor %}
)

select from_boxes.group_id, from_boxes.people as people_from_boxes, group_counts.people_in_group
from from_boxes
left join group_counts on group_counts.group_id = from_boxes.group_id
where coalesce(group_counts.people_in_group, 0) != from_boxes.people
{%- endif %}
