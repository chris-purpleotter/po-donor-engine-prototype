{#- "Start from" boxes must select exactly the segment's people at the latest month-end. -#}
{% test pocore_segment_boxes_match(model) %}
select segment_id, people_in_segment, people_matching_boxes, start_from_boxes
from {{ model }}
where start_from_boxes is not null
  and people_matching_boxes <> people_in_segment
{% endtest %}
