{#
  pocore__person__segment__month_end — who is in which segment at each month-end (SPEC §5a).
  ONE ROW = one segment x one person x one month-end. Segments may overlap: a person can be in
  several segments at the same month-end (e.g. a standard segment and a custom one).

  What a segment is: a named, versioned filter (one `rule`, a SQL WHERE condition) on the
  person. Two kinds, both from pocore_client_config__all_segments():
    standard  std_*_vN   engine-defined, the same for every client (pocore_engine_config__standard_segments)
    custom    cust_*_vN  the client's `segments` setting (module__segment.segments)

  What a rule can see:
    - who the person is: the columns of pocore__person (pocore_columns__person()), and every
      column of the client's own people model (pocore_client_config__client_columns: no attr_ prefix,
      nothing to configure)
    - what was true AS OF the month-end: the looking-back columns of
      pocore__person__month_end (pocore_columns__person_month_end())
  The outcome columns (gave_90d, revenue_365d ...) describe the FUTURE after the month-end
  and are deliberately not selected, so a rule can't peek ahead: a rule that names one fails
  with "column not found".

  Every segment also gets the default population filter (individuals who aren't deceased),
  and every rule is wrapped in brackets so an `or` inside it can't escape that filter.
#}

{%- set custom_segments = pocore_client_config__module('segment').segments -%}
{%- set segments = pocore_client_config__all_segments() -%}

{#- Validate segment ids at compile time: fail loudly instead of producing odd segments. -#}
{%- set seen_ids = [] -%}
{%- for segment in segments -%}
    {%- if segment.id in seen_ids -%}
        {{ exceptions.raise_compiler_error("po_core: duplicate segment id '" ~ segment.id ~ "'") }}
    {%- endif -%}
    {%- do seen_ids.append(segment.id) -%}
    {%- if not modules.re.match('^[a-z0-9_]+_v[0-9]+$', segment.id) -%}
        {{ exceptions.raise_compiler_error("po_core: segment id '" ~ segment.id ~ "' must be lowercase snake_case ending in _v<N>") }}
    {%- endif -%}
{%- endfor -%}
{%- for segment in custom_segments -%}
    {%- if not segment.id.startswith('cust_') -%}
        {{ exceptions.raise_compiler_error("po_core: custom segment id '" ~ segment.id ~ "' must start with cust_") }}
    {%- endif -%}
{%- endfor -%}

{#- Migration guard: an old client setting that no longer does anything. Fail rather than ignore it. -#}
{%- if var('baseline_breakdowns', none) is not none -%}
    {{ exceptions.raise_compiler_error("po_core: var 'baseline_breakdowns' was removed in v0.3.0. Write each population as its own segment.") }}
{%- endif -%}

{%- set default_population_filter = "person_type = 'individual' and not is_deceased" -%}
{%- set client_columns = pocore_client_config__client_columns('people',
        ['person_id', 'snapshot_date'] + pocore_columns__person() + pocore_columns__person_month_end()) -%}

with

pocore__person__month_end as (select * from {{ ref('pocore__person__month_end') }}),

pocore__person as (select * from {{ ref('pocore__person') }}),

-- the client's own person columns, as they are now (their people model)
client_people as (
    select
        cast(person_id as {{ dbt.type_string() }}) as person_id
        {%- for c in client_columns %},
        {{ c }}
        {%- endfor %}
    from {{ pocore_client_config__input_model('people') }}
),

-- One row per person x month-end: everything a segment rule may use, and nothing from the future.
person_state_at_month_end as (
    select
        pocore__person.person_id,
        pocore__person__month_end.month_end_date as snapshot_date,
        {%- for c in pocore_columns__person() %}
        pocore__person.{{ c }},
        {%- endfor %}
        {%- for c in client_columns %}
        client_people.{{ c }},
        {%- endfor %}
        {%- for c in pocore_columns__person_month_end() %}
        pocore__person__month_end.{{ c }}{{ ',' if not loop.last }}
        {%- endfor %}
    from pocore__person__month_end
    inner join pocore__person
        on pocore__person.person_id = pocore__person__month_end.person_id
    left join client_people
        on client_people.person_id = pocore__person.person_id
),

-- The default population every segment starts from.
default_population as (
    select * from person_state_at_month_end
    where {{ default_population_filter }}
)

{#- One SELECT per segment, glued with UNION ALL: the people in the default population who match its rule. -#}
{% for segment in segments %}
{% if not loop.first %}union all{% endif %}
select
    '{{ segment.id }}'                                                as segment_id,
    {{ pocore_helpers__string_literal(segment.label) }}               as segment_label,
    '{{ "standard" if segment.id.startswith("std_") else "custom" }}' as segment_source,
    person_id,
    snapshot_date as month_end_date
from default_population
where ({{ segment.rule }})
{% endfor %}
