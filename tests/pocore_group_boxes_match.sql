{{ config(enabled=pocore_client_config__module_enabled('insights')) }}

-- "Start from" must show exactly the group (v0.19.0): for every group with boxes in the report, its people
-- now (pocore_foundation__group) equal the people at the latest month-end whose values are those boxes, counted
-- as the report's "Try a different group" counts them (individuals, not deceased; engine columns from the
-- foundation, the client's own columns from their people model). Returns the groups that disagree. Zero rows = pass.
-- Groups and their boxes come from pocore_client_config__group_boxes() (only groups whose box dimensions are
-- all report dimensions). With none, the test selects nothing and passes.

{%- set groups = pocore_client_config__group_boxes() %}
{%- set value_of = {} %}
{%- for d in pocore_client_config__insights_settings().dimensions %}
    {%- for b in d.bands %}{% do value_of.update({d.name ~ '|' ~ b.label: b.value}) %}{% endfor %}
{%- endfor %}

{%- if groups | length == 0 %}
select 1 as group_id where 1 = 0
{%- else %}
{%- set client_columns = pocore_client_config__client_columns('people',
        ['person_id'] + pocore_columns__person() + pocore_columns__person_month_end()) %}
with pocore_foundation__person__month_end as (select * from {{ ref('pocore_foundation__person__month_end') }}),

pocore_foundation__person as (select * from {{ ref('pocore_foundation__person') }}),

client_people as (
    select cast(person_id as {{ dbt.type_string() }}) as person_id {%- for c in client_columns %}, {{ c }}{% endfor %}
    from {{ pocore_client_config__input_model('people') }}
),

people_now as (
    select
        pocore_foundation__person__month_end.*
        {%- for c in client_columns %}, client_people.{{ c }}{% endfor %}
    from pocore_foundation__person__month_end
    inner join pocore_foundation__person
        on pocore_foundation__person.person_id = pocore_foundation__person__month_end.person_id
    left join client_people
        on client_people.person_id = pocore_foundation__person__month_end.person_id
    where pocore_foundation__person__month_end.month_end_date
            = (select max(month_end_date) from pocore_foundation__person__month_end)
      and pocore_foundation__person.person_type = 'individual'
      and not pocore_foundation__person.is_deceased
),

group_counts as (select group_id, people_in_group from {{ ref('pocore_foundation__group') }}),

-- One row per group: the people now whose values are its boxes. Values inside one dimension are OR'd (`in`),
-- dimensions are AND'd; a box is the label the report shows, so a lifecycle stage is turned back into its id.
from_boxes as (
    {%- for g in groups %}
    select {{ pocore_helpers__string_literal(g.group_id) }} as group_id, count(*) as people
    from people_now
    where {% for b in g.boxes %}cast({{ b.dimension }} as {{ dbt.type_string() }}) in ({% for v in b['values'] %}{{ pocore_helpers__string_literal(value_of.get(b.dimension ~ '|' ~ v, v)) }}{% if not loop.last %}, {% endif %}{% endfor %}){% if not loop.last %} and {% endif %}{% endfor %}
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
