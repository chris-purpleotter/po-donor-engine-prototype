{#
  pocore__segment — ONE ROW PER SEGMENT, as of the latest month-end.
  Our opinion on where to focus: how many people are in each segment now, how they normally
  do on the segment's primary KPI, whether a test is worth running, and what a lift is worth.

  All the SQL lives in macro pocore_sql__segment_summary (macros/sql/): it reads only
  pocore_segment__power (the module's test-planning statistics, themselves built from
  pocore_segment__baselines__month, i.e. segment membership joined to foundation outcomes) and
  picks, for each segment, its primary KPI and window at the default lookback and holdout.
#}
{{ pocore_sql__segment_summary() }}
