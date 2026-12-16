{#
  The fixed touch channels (DESIGN_touches.md, "The contract"). Every client's "mail" means the same thing, so the
  report, saved queries and benchmarks compare. A new channel is a small engine change, on purpose; a client's own
  detail goes in campaign or in extra columns on their conform model.
#}
{% macro pocore_engine_config__touch_channels() %}
    {{ return(['email', 'mail', 'call', 'sms', 'event', 'petition']) }}
{% endmacro %}
