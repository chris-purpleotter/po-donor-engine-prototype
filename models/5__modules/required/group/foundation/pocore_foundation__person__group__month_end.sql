{#
  pocore_foundation__person__group__month_end — who is in which group at each month-end (SPEC §5a).
  ONE ROW = one group x one person x one month-end. Groups may overlap: a person can be in
  several groups at the same month-end (e.g. a standard group and a custom one).

  What a group is: a named, versioned filter (one `rule`, a SQL WHERE condition) on the
  person. Two kinds, both from pocore_client_config__all_groups():
    standard  std_*_vN   engine-defined, the same for every client (pocore_engine_config__standard_groups)
    custom    cust_*_vN  the client's `groups` setting (module__group.groups)

  What a rule can see:
    - who the person is: the columns of pocore_foundation__person (pocore_columns__person()), and every
      column of the client's own people model (pocore_client_config__client_columns: no attr_ prefix,
      nothing to configure)
    - what was true AS OF the month-end: the looking-back columns of
      pocore_foundation__person__month_end (pocore_columns__person_month_end())
  The outcome columns (gave_90d, revenue_365d ...) describe the FUTURE after the month-end
  and are deliberately not selected, so a rule can't peek ahead: a rule that names one fails
  with "column not found".

  Every group also gets the default population filter (individuals who aren't deceased),
  and every rule is wrapped in brackets so an `or` inside it can't escape that filter.
#}

{%- set custom_groups = pocore_client_config__module('group').groups -%}
{%- set groups = pocore_client_config__all_groups() -%}

{#- Validate group ids at compile time: fail loudly instead of producing odd groups. -#}
{%- set seen_ids = [] -%}
{%- for group in groups -%}
    {%- if group.id in seen_ids -%}
        {{ exceptions.raise_compiler_error("po_core: duplicate group id '" ~ group.id ~ "'") }}
    {%- endif -%}
    {%- do seen_ids.append(group.id) -%}
    {%- if not modules.re.match('^[a-z0-9_]+_v[0-9]+$', group.id) -%}
        {{ exceptions.raise_compiler_error("po_core: group id '" ~ group.id ~ "' must be lowercase snake_case ending in _v<N>") }}
    {%- endif -%}
{%- endfor -%}
{%- for group in custom_groups -%}
    {%- if not group.id.startswith('cust_') -%}
        {{ exceptions.raise_compiler_error("po_core: custom group id '" ~ group.id ~ "' must start with cust_") }}
    {%- endif -%}
{%- endfor -%}

{#- Migration guard: an old client setting that no longer does anything. Fail rather than ignore it. -#}
{%- if var('baseline_breakdowns', none) is not none -%}
    {{ exceptions.raise_compiler_error("po_core: var 'baseline_breakdowns' was removed in v0.3.0. Write each population as its own group.") }}
{%- endif -%}

{%- set default_population_filter = "person_type = 'individual' and not is_deceased" -%}
{%- set client_columns = pocore_client_config__client_columns('people',
        ['person_id', 'snapshot_date'] + pocore_columns__person() + pocore_columns__person_month_end()) -%}

with

pocore_foundation__person__month_end as (select * from {{ ref('pocore_foundation__person__month_end') }}),

pocore_foundation__person as (select * from {{ ref('pocore_foundation__person') }}),

-- the client's own person columns, as they are now (their people model)
client_people as (
    select
        cast(person_id as {{ dbt.type_string() }}) as person_id
        {%- for c in client_columns %},
        {{ c }}
        {%- endfor %}
    from {{ pocore_client_config__input_model('people') }}
),

-- One row per person x month-end: everything a group rule may use, and nothing from the future.
person_state_at_month_end as (
    select
        pocore_foundation__person.person_id,
        pocore_foundation__person__month_end.month_end_date as snapshot_date,
        {%- for c in pocore_columns__person() %}
        pocore_foundation__person.{{ c }},
        {%- endfor %}
        {%- for c in client_columns %}
        client_people.{{ c }},
        {%- endfor %}
        {%- for c in pocore_columns__person_month_end() %}
        pocore_foundation__person__month_end.{{ c }}{{ ',' if not loop.last }}
        {%- endfor %}
    from pocore_foundation__person__month_end
    inner join pocore_foundation__person
        on pocore_foundation__person.person_id = pocore_foundation__person__month_end.person_id
    left join client_people
        on client_people.person_id = pocore_foundation__person.person_id
),

-- The default population every group starts from.
default_population as (
    select * from person_state_at_month_end
    where {{ default_population_filter }}
)

{#- One SELECT per group, glued with UNION ALL: the people in the default population who match its rule. -#}
{% for group in groups %}
{% if not loop.first %}union all{% endif %}
select
    '{{ group.id }}'                                                as group_id,
    {{ pocore_helpers__string_literal(group.label) }}               as group_label,
    '{{ "standard" if group.id.startswith("std_") else "custom" }}' as group_source,
    person_id,
    snapshot_date as month_end_date
from default_population
where ({{ group.rule }})
{% endfor %}
