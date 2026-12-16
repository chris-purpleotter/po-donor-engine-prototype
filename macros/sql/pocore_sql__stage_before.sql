{#
  The person's lifecycle stage at the month-end before an event, never null (pocore__event__gift.stage_at_gift,
  pocore__event__activity.stage_before). Where the month-end row is missing, says why:
    not_yet_on_file   the month-end is inside the snapshot history, but the person had no row then: they joined the
                      file after it (a new sign-up, a first-time giver). A real state, not missing data.
    before_history    the month-end is before the first month-end the engine looks at (snapshot_lookback_months):
                      the stage is unknown.
  Arguments: the joined lookback stage, the month-end before the event, and the first month-end of the history.
#}
{% macro pocore_sql__stage_before(stage_column, month_end_column, first_month_end_column) %}
    coalesce(
        {{ stage_column }},
        case when {{ month_end_column }} < {{ first_month_end_column }} then 'before_history' else 'not_yet_on_file' end
    )
{%- endmacro %}
