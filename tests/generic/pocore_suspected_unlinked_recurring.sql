{% test pocore_suspected_unlinked_recurring(model) %}
{{ config(severity = 'warn') }}
{{ pocore_sql__suspected_unlinked_recurring(model) }}
{% endtest %}
