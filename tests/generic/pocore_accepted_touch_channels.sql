{#
  Column holds only pocore_engine_config__touch_channels() plus `also`. A macro because YAML accepted_values can't call one.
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
