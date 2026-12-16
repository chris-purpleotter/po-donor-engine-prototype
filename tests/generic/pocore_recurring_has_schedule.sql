{#- Recurring payments need a recurring_schedule_id: the qualifying-gift rule uses it. -#}
{% test pocore_recurring_has_schedule(model) %}
select *
from {{ model }}
where gift_type = 'recurring'
  and recurring_schedule_id is null
{% endtest %}
