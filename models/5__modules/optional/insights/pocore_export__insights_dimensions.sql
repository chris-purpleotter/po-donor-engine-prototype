{{ config(enabled=pocore_client_config__module_enabled('insights')) }}

{#
  pocore_export__insights_dimensions — the checkboxes of "Try a different group" (Supporter
  Insights' Test planning tab), in order.
  ONE ROW PER DIMENSION (plain columns: band_label/band_sql null) or PER VALUE (lifecycle stages and
  band columns, whose values the engine knows in order). section: who / giving / reach (v0.19.0).
  band_sql is the exact SQL the report puts into the group rules it generates, so a tracked
  group contains exactly the people someone saw in the report.

  The dimensions and their known values come from pocore_client_config__insights_settings() (its
  'bands' list per dimension). No table is read: the SQL is one literal select per row, glued with
  union all.
#}

{%- set insights_settings = pocore_client_config__insights_settings() -%}
{%- set str = dbt.type_string() -%}

{% for d in insights_settings.dimensions %}
{%- set dpos = loop.index %}   {# the dimension's position, kept before the inner loop overwrites loop #}
{%- if not loop.first %}
union all
{%- endif %}
{%- if d.bands %}
{# known values: one row per value #}
{%- for b in d.bands %}
{%- if not loop.first %}
union all
{%- endif %}
select
    '{{ d.name }}'                                                  as dimension,
    cast({{ pocore_helpers__string_literal(d.label) }} as {{ str }})        as label,
    {{ dpos }}                                                      as dimension_position,
    '{{ d.section }}'                                               as section,
    cast({{ pocore_helpers__string_literal(b.label) }} as {{ str }})        as band_label,
    cast({{ pocore_helpers__string_literal(b.sql) }} as {{ str }})          as band_sql,
    {{ loop.index }}                                                as band_position
{%- endfor %}
{%- else %}
{# plain column: one row, the report lists the values it finds #}
select
    '{{ d.name }}'                                                  as dimension,
    cast({{ pocore_helpers__string_literal(d.label) }} as {{ str }})        as label,
    {{ dpos }}                                                      as dimension_position,
    '{{ d.section }}'                                               as section,
    cast(null as {{ str }})                                         as band_label,
    cast(null as {{ str }})                                         as band_sql,
    cast(null as {{ dbt.type_int() }})                              as band_position
{%- endif %}
{% endfor %}
