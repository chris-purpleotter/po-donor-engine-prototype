{{ config(enabled=pocore_client_config__module_enabled('cohort')) }}

{#
  pocore__cohort__age — ONE ROW PER COHORT x AGE (whole cohorts). Two cohort types:

    first_recurring   monthly donors, by the fiscal year of their first recurring payment;
                      age_months = every month of life (1 = that month). Survival and recurring
                      revenue per month, value (LTV) to date, return per $1 of acquisition cost.
    first_gift        all donors, by the fiscal year of their first gift; age_months = the
                      module__cohort.value_horizons_months (3, 6, 12, 24, 36 by default). Value to
                      date (all eligible giving), capped at the cohort's 95th percentile and uncapped,
                      second-gift rate, return per $1.

  ALWAYS FILTER TO ONE cohort_type: a monthly donor is in both. Columns that don't apply to a
  cohort_type are null on its rows. people_started is the cohort size, repeated on every age row:
  don't sum it over ages. By acquisition channel (with the value index): pocore__cohort__age__breakdown.
  Shared SQL: macros/sql/pocore_sql__cohort_age.sql.
#}

{{ pocore_sql__cohort_age(breakdown=false) }}
