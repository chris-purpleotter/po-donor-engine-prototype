{{ config(enabled=pocore_client_config__module_enabled('insights')) }}

-- "Start from" must show exactly the segment (v0.19.0): for every segment with boxes in the report, its people
-- now (pocore__segment) equal the people at the latest month-end whose values are those boxes, counted
-- as the report's "Try a different segment" counts them (individuals, not deceased; engine columns from the
-- foundation, the client's own columns from their people model). Returns the segments that disagree. Zero rows = pass.
-- Segments and their boxes come from pocore_client_config__segment_boxes() (only segments whose box dimensions are
-- all report dimensions). With none, the test selects nothing and passes.

{%- set segments = pocore_client_config__segment_boxes() %}
{%- set value_of = {} %}
{%- for d in pocore_client_config__insights_settings().dimensions %}
    {%- for b in d.bands %}{% do value_of.update({d.name ~ '|' ~ b.label: b.value}) %}{% endfor %}
{%- endfor %}

{%- if segments | length == 0 %}
select 1 as segment_id where 1 = 0
{%- else %}
{%- set client_columns = pocore_client_config__client_columns('people',
        ['person_id'] + pocore_columns__person() + pocore_columns__person_month_end()) %}
with pocore__person__month_end as (select * from {{ ref('pocore__person__month_end') }}),

pocore__person as (select * from {{ ref('pocore__person') }}),

client_people as (
    select cast(person_id as {{ dbt.type_string() }}) as person_id {%- for c in client_columns %}, {{ c }}{% endfor %}
    from {{ pocore_client_config__input_model('people') }}
),

people_now as (
    select
        pocore__person__month_end.*
        {%- for c in client_columns %}, client_people.{{ c }}{% endfor %}
    from pocore__person__month_end
    inner join pocore__person
        on pocore__person.person_id = pocore__person__month_end.person_id
    left join client_people
        on client_people.person_id = pocore__person__month_end.person_id
    where pocore__person__month_end.month_end_date
            = (select max(month_end_date) from pocore__person__month_end)
      and pocore__person.person_type = 'individual'
      and not pocore__person.is_deceased
),

segment_counts as (select segment_id, people_in_segment from {{ ref('pocore__segment') }}),

-- One row per segment: the people now whose values are its boxes. Values inside one dimension are OR'd (`in`),
-- dimensions are AND'd; a box is the label the report shows, so a lifecycle stage is turned back into its id.
from_boxes as (
    {%- for g in segments %}
    select {{ pocore_helpers__string_literal(g.segment_id) }} as segment_id, count(*) as people
    from people_now
    where {% for b in g.boxes %}cast({{ b.dimension }} as {{ dbt.type_string() }}) in ({% for v in b['values'] %}{{ pocore_helpers__string_literal(value_of.get(b.dimension ~ '|' ~ v, v)) }}{% if not loop.last %}, {% endif %}{% endfor %}){% if not loop.last %} and {% endif %}{% endfor %}
    {%- if not loop.last %}
    union all
    {%- endif %}
    {%- endfor %}
)

select from_boxes.segment_id, from_boxes.people as people_from_boxes, segment_counts.people_in_segment
from from_boxes
left join segment_counts on segment_counts.segment_id = from_boxes.segment_id
where coalesce(segment_counts.people_in_segment, 0) != from_boxes.people
{%- endif %}
