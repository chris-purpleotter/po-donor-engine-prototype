{#
  One number for "active" (gave in the last N days), the win-back gap, and the lapsed range,
  so those definitions can't drift apart.
#}
{% macro pocore_engine_config__active_days() %} {{ return(365) }}{% endmacro %}
