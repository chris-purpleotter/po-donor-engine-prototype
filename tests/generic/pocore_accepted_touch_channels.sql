{#
  The column holds only the fixed touch channels (pocore_engine_config__touch_channels), plus any extra values
  given. One list in one macro: a YAML accepted_values can't call it.
  Usage: data_tests: [{pocore_accepted_touch_channels: {arguments: {also: ['gift']}}}]
#}
{% test pocore_accepted_touch_channels(model, column_name, also=[]) %}
{%- set allowed = pocore_engine_config__touch_channels() + also %}
select {{ column_name }} as unexpected_value, count(*) as row_count
from {{ model }}
where {{ column_name }} not in (
    {%- for value in allowed %}{{ pocore_helpers__string_literal(value) }}{{ ", " if not loop.last }}{% endfor -%}
)
group by {{ column_name }}
{% endtest %}
