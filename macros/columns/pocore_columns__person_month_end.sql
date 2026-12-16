{#
  The looking-back columns of pocore__snapshot__person_month_end, calculated in
  pocore_rollup__person__month_end_lookback. Looking-ahead outcome columns are not in this list.
#}
{% macro pocore_columns__person_month_end() %}
    {%- set columns = [
        'lifecycle_stage', 'is_new_donor', 'is_reactivated', 'gave_prior_year_not_ytd',
        'first_gift_date', 'first_gift_amount', 'first_gift_band',
        'last_gift_date',
        'days_since_created', 'days_since_first_gift', 'days_since_last_gift', 'days_since_last_recurring',
        'days_since_reactivation', 'reactivations_lifetime',
        'gift_count_12m', 'net_giving_12m', 'gift_count_lifetime', 'net_giving_lifetime', 'lifetime_giving_band',
        'net_giving_ytd', 'net_giving_prior_year',
        'largest_gift_lifetime', 'largest_gift_12m', 'last_gift_amount'
    ] -%}
    {{ return(columns) }}
{% endmacro %}
