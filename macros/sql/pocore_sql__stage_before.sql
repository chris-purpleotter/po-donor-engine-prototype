{#
  The lifecycle stage at the month-end before an event, never null. A missing month-end row is
  'before_history' (before the snapshot's first month-end) or 'not_yet_on_file' (the person joined later).
#}
{% macro pocore_sql__stage_before(stage_column, month_end_column, first_month_end_column) %}
    coalesce(
        {{ stage_column }},
        case when {{ month_end_column }} < {{ first_month_end_column }} then 'before_history' else 'not_yet_on_file' end
    )
{%- endmacro %}
