{#- Each acquisition_channel sits in one acquisition_channel_group: the channel and group views must agree. -#}
{% test pocore_one_group_per_channel(model) %}
select acquisition_channel, count(distinct coalesce(acquisition_channel_group, '')) as channel_groups
from {{ model }}
group by acquisition_channel
having count(distinct coalesce(acquisition_channel_group, '')) > 1
{% endtest %}
