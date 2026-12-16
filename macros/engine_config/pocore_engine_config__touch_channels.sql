{#- The fixed touch channels; the same for every client. -#}
{% macro pocore_engine_config__touch_channels() %}
    {{ return(['email', 'mail', 'call', 'sms', 'event', 'petition']) }}
{% endmacro %}
