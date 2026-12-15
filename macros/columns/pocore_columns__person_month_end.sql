{#
  The looking-back columns of pocore__person__month_end: what was true about each
  person AS OF a month-end, worked out from their gifts up to that date.

  The engine's standard columns, calculated in pocore_rollup__person__month_end_lookback. The same list for every
  client: never edited for one.

  Edit this only when the ENGINE gains a new standard column for every client: calculate it
  in pocore_rollup__person__month_end_lookback, then add its name here.
  Used by: pocore__person__month_end. These are what segment rules may use; the looking-AHEAD outcome columns are
  deliberately not in this list (a rule must not peek at what happened after the month-end).
#}
{% macro pocore_columns__person_month_end() %}
    {%- set columns = [
        'lifecycle_stage', 'is_new_donor', 'is_reactivated', 'is_recurring_active', 'gave_prior_year_not_ytd',
        'first_gift_date', 'first_gift_amount', 'first_gift_band', 'first_gift_year',
        'last_gift_date', 'last_gift_year',
        'days_since_created', 'days_since_first_gift', 'days_since_last_gift', 'days_since_last_recurring',
        'days_since_reactivation', 'reactivations_lifetime',
        'gift_count_12m', 'net_giving_12m', 'gift_count_lifetime', 'net_giving_lifetime', 'lifetime_giving_band',
        'net_giving_ytd', 'net_giving_prior_year',
        'largest_gift_lifetime', 'largest_gift_12m', 'last_gift_amount'
    ] -%}
    {{ return(columns) }}
{% endmacro %}
