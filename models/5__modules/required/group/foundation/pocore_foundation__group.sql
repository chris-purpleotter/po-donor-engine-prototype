{#
  pocore_foundation__group — ONE ROW PER GROUP, as of the latest month-end.
  Our opinion on where to focus: how many people are in each group now, how they normally
  do on the group's primary KPI, whether a test is worth running, and what a lift is worth.

  All the SQL lives in macro pocore_sql__group_summary (macros/sql/): it reads only
  pocore_group__power (the module's test-planning statistics, themselves built from
  pocore_group__baselines__month, i.e. group membership joined to foundation outcomes) and
  picks, for each group, its primary KPI and window at the default lookback and holdout.
#}
{{ pocore_sql__group_summary() }}
