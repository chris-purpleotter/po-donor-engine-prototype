{#
  pocore_group__membership__month — who is in which group at each month-end (SPEC §5a).
  One row per group_id x person_id x month_end_date. Groups may overlap.

  MODULE group, reading only the foundation. Rules see who the person is (pocore_foundation__person)
  and what was true AS OF the month-end (the looking-back columns of
  pocore_foundation__person__month_end), and nothing else: the outcome columns (gave_90d ...)
  are deliberately not selected, so a rule can't peek at the future. A rule that names one fails
  with "column not found".

  A group is a named, versioned filter (one rule) on the person's attributes and looking-back
  state: standard (pocore_engine_config__standard_groups()) or custom (the client's `groups` var).
  v0.14.0 removed split_by, standard_splits and group_sets: any population worth watching is
  written as its own group, so every group reads the same way.
  Every row gets the default population filter (individuals, not deceased), and every rule is
  wrapped in brackets so an `or` inside it can't escape.
#}

{%- set custom = pocore_client_config__module('group').groups -%}
{%- set groups = pocore_client_config__all_groups() -%}
{%- set str = dbt.type_string() -%}

{#- Validate naming at compile time: fail loudly instead of producing odd groups. -#}
{%- set seen = [] -%}
{%- for s in groups -%}
    {%- if s.id in seen -%}
        {{ exceptions.raise_compiler_error("po_core: duplicate group id '" ~ s.id ~ "'") }}
    {%- endif -%}
    {%- do seen.append(s.id) -%}
    {%- if not modules.re.match('^[a-z0-9_]+_v[0-9]+$', s.id) -%}
        {{ exceptions.raise_compiler_error("po_core: group id '" ~ s.id ~ "' must be lowercase snake_case ending in _v<N>") }}
    {%- endif -%}
{%- endfor -%}
{%- for s in custom -%}
    {%- if not s.id.startswith('cust_') -%}
        {{ exceptions.raise_compiler_error("po_core: custom group id '" ~ s.id ~ "' must start with cust_") }}
    {%- endif -%}
{%- endfor -%}

{%- if var('baseline_breakdowns', none) is not none -%}
    {{ exceptions.raise_compiler_error("po_core: var 'baseline_breakdowns' was removed in v0.3.0. Write each population as its own group.") }}
{%- endif -%}

{%- set population = "person_type = 'individual' and not is_deceased" -%}

with

pocore_foundation__person__month_end as (select * from {{ ref('pocore_foundation__person__month_end') }}),

pocore_foundation__person as (select * from {{ ref('pocore_foundation__person') }}),

snapshot as (
    select
        person.person_id,
        month_end.month_end_date as snapshot_date,
        {%- for c in pocore_columns__person() %}
        person.{{ c }},
        {%- endfor %}
        {%- for c in pocore_columns__person_month_end() %}
        month_end.{{ c }}{{ ',' if not loop.last }}
        {%- endfor %}
    from pocore_foundation__person__month_end as month_end
    inner join pocore_foundation__person as person
        on person.person_id = month_end.person_id
),

population as (
    select * from snapshot
    where {{ population }}
)

{% for s in groups %}
{% if not loop.first %}union all{% endif %}
select
    '{{ s.id }}'                                                as group_id,
    {{ pocore_helpers__string_literal(s.label) }}                        as group_label,
    '{{ "standard" if s.id.startswith("std_") else "custom" }}' as group_source,
    person_id,
    snapshot_date as month_end_date
from population
where ({{ s.rule }})
{% endfor %}

