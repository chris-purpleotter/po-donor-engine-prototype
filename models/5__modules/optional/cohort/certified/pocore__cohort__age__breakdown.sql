{{ config(enabled=pocore_client_config__module_enabled('cohort')) }}

{#
  pocore__cohort__age__breakdown — ONE ROW PER COHORT x AGE x BREAKDOWN VALUE. The same columns as
  pocore__cohort__age, split by acquisition channel (breakdown_by = 'acquisition_channel'), plus
  for first_gift cohorts:
    value_index                  capped value per donor / the whole cohort's (1.0 = average)
    cohort_capped_value_to_date  the whole cohort's capped value per donor (the index denominator)
  Within one cohort_type and breakdown_by, counts and revenue add up to pocore__cohort__age.
  The cap is the whole cohort's, shared by every channel.
#}

{{ pocore_sql__cohort_age(breakdown=true) }}
