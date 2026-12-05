{{ config(enabled=pocore_client_config__module_enabled('insights')) }}

{#
  pocore_export__insights_group_boxes — "Start from" in Supporter Insights (v0.19.0).
  ONE ROW PER GROUP x DIMENSION x VALUE: the checkboxes that make up a group exactly, as the report shows
  them. Only groups that declare boxes, and whose box dimensions are all report dimensions
  (pocore_client_config__group_boxes). pocore_group_boxes_match checks the counts agree.

  No table is read: the macro's nested list (group -> boxes -> values) is flattened into one row
  per value, then written as literal selects glued with union all. Lifecycle stages arrive as
  their labels (the macro converts stage ids), as the report shows them.
#}

{%- set groups = pocore_client_config__group_boxes() -%}
{%- set str = dbt.type_string() -%}

{#- flatten: one dict per group x dimension x value -#}
{%- set rows = [] -%}
{%- for g in groups -%}{%- for b in g.boxes -%}{%- for v in b['values'] -%}
    {%- do rows.append({'group_id': g.group_id, 'dimension': b.dimension, 'value': v}) -%}
{%- endfor -%}{%- endfor -%}{%- endfor -%}

{%- if rows | length == 0 %}
{#- no group declares boxes: an empty table with the same columns -#}
select cast(null as {{ str }}) as group_id, cast(null as {{ str }}) as dimension, cast(null as {{ str }}) as value
where 1 = 0
{%- else %}
{%- for r in rows %}
select cast({{ pocore_helpers__string_literal(r.group_id) }} as {{ str }}) as group_id,
       cast({{ pocore_helpers__string_literal(r.dimension) }} as {{ str }}) as dimension,
       cast({{ pocore_helpers__string_literal(r.value) }} as {{ str }}) as value
{%- if not loop.last %} union all{% endif %}
{%- endfor %}
{%- endif %}
