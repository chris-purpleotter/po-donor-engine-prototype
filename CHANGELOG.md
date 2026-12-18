# Changelog

## 0.35.0

- **`gave_every_year_since_first_gift`** on the person x fiscal year table: gave this year and in every fiscal year
  since their first gift (never missed a year); false otherwise. Unlike `donor_group`, someone who missed a year and
  came back stays false in the years after. Test `assert_gave_every_year` works it out a second way.
- **Breaking: `one_time_donors_by_status` is now `one_time_donors_kept_or_came_back`**, grouped by the new column
  instead of `movement_status`: two groups that add up to the year's donors, in place of five statuses. Copy
  `_foundation__saved_queries.yml` and `foundation__snapshot__person_fiscal_year.yml` again, and rename the saved
  query in your fetch list.
- `dbt_project.yml` no longer has a `version:` line: dbt doesn't use it for a git package. The version lives in
  `pocore_engine_config__version()` only (it is written into every build as `engine_version`).

## 0.34.0

- **Last 12 months now come from the month-end snapshot**: `snapshot_donors_12m` (people with a gift in the 12
  months up to the month-end: active donors) and `snapshot_net_giving_12m`, on the engine's `gift_count_12m` and
  `net_giving_12m` columns. They replace `donors_rolling_12m` and `eligible_gift_amount_rolling_12m`, MetricFlow
  cumulative metrics that went wrong when a window emptied: MetricFlow drops the days with nothing in the window, so
  such a month showed an earlier day's number or had no row. The new metrics are 0 then, and a year shows its last
  month-end. Copy `foundation__event__gift.yml` and `foundation__snapshot__person_month_end.yml` again, and use the
  new names. (The two OSI warnings at parse came from the old metrics and are gone.)
- A check in `saved_query_expectations.yml` can be an `mf query` (`metrics:` / `group_by:` / `where:`) instead of a
  saved query. The 12-month metrics are checked by month and by year.

## 0.33.0

- **`integration_reference/` is now `foundation_template/`**: same files, a name that says what it is (the template
  for the client's `models/foundation/`), not part of the tests. Nothing to copy again; update any notes or scripts
  that name the old folder.
- The repo holds only the package, its template, its tests and SPEC: design notes, guides and MEASURES are no
  longer in the repo. No change to any model, macro or YAML.

## 0.32.0

- **`acquisition_channel_group` is a required people column**: the client's reporting group for
  `acquisition_channel` (a handful of groups, one per channel; the new `pocore_one_group_per_channel` test fails the
  build otherwise). Conform writes it, usually a `case` on the channel; a client with few clean channels sets it to
  `acquisition_channel`. On `pocore__entity__person` and the `person` semantic model (`person__acquisition_channel_group`).
  A client that already had this column as its own: delete its `dimension:` line under `# ---- client columns ----`
  and copy `foundation__entity__person.yml` again.
- **Eight more standard saved queries**, with hand-worked CI expectations: `new_donors_by_year_and_channel_group`,
  `giving_by_year_and_channel_group`, `sustainer_value_by_month`, `sustainer_starts_and_cost`,
  `cohort_donors_by_status`, `cohort_retention_by_year` (by channel group), `second_gift_by_signup_timing` and
  `one_time_donors_by_status`. The standard report now reads engine saved queries only. Copy
  `_foundation__saved_queries.yml` again and delete any client copies of these names.
- **`channel_payback` and `segment_planning` say how to read them**: their numbers are worked out per row
  (dimensions, not metrics), so the descriptions say never to add or average them across rows, and where to get
  pooled numbers instead. Copy `foundation__entity__segment.yml` again.

## 0.31.0

- **Each group's share of the year's new donors**: `new_donor_share_of_year` on the fiscal-year table (1 / the
  year's new donors, on each new donor's row) and the `fiscal_year_new_donor_share` metric; grouped by channel the
  shares add up to 1, and the largest is how much recruitment leans on one route. In
  `donor_file_by_year_and_channel`. Copy `foundation__snapshot__person_fiscal_year.yml` and
  `_foundation__saved_queries.yml` again.
- **Lead conversion at 1 month**: the lead-age table has a month-1 row (ages 1, 3, 6, 12, 24, 36, 60), so
  `lead_conversion_by_age` shows how many sign-ups give within their first month. Copy
  `foundation__cohort__person_lead_age.yml` again.

## 0.30.0

- **Return per $1 on the payback table**: `return_per_dollar_3m` / `_6m` / `_12m` / `_24m` / `_36m` (raised per
  donor / cost per new donor; 1.0 = paid back) and `raised_per_donor_36m`, finished numbers only. In
  `channel_payback`. Copy `foundation__cohort__channel_payback.yml` and `_foundation__saved_queries.yml` again.
- **Value index against the same year's new donors**: `cohort_capped_value_per_donor` on the donor-age table (the
  whole cohort's capped value per observed donor, on every row) and the `value_index` metric (a group's capped value
  per donor / the whole cohort's; works by channel or any person column). In `new_donor_value_by_age_and_channel`.
  Copy `foundation__cohort__person_donor_age.yml` again.

## 0.29.0

- **Sustainer LTV: `amount_to_date` on the sustainer-month table and the `sustainer_value_to_date` metric**:
  everything a monthly donor gave from month 1 to month N / the monthly donors who have reached month N (only
  finished months, never an estimate). In `monthly_donor_retention_by_year` and `..._by_year_and_channel`. Copy
  `foundation__cohort__person_sustainer_month.yml` and `_foundation__saved_queries.yml` again.
- **LTV:CPA: `acquisition_cost` on the sustainer-month table and the `sustainer_value_to_cost` metric**: value to
  date / recruitment cost for the same monthly donors (those with a known cost who have reached month N); 1.0 = paid
  back. In the same two saved queries.
- The acquisition table works out `first_monthly_month` from gifts itself (it no longer reads the sustainer-month
  table, which now reads its cost from it); a fixture test checks the two agree.

## 0.28.0

- **The active stage's label says it excludes monthly donors:** "Active, one-time (gave in last 12 months)"
  (sustainers are their own stage).
- **Breaking: the pocore-insights report is retired.** The report is now the client's own dbt Charts board over
  `mf query` CSVs (see demo-client). Gone: the `pocore_report__settings` macro, the `module__insights` settings
  `client_name` and `dimensions` (delete them from your `dbt_project.yml`), the measures' report wording, and the
  `saved_query_tables` list (delete it; nothing reads it).

## 0.27.0

- **`fiscal_year_label` on the fiscal-year table**: the year as a report shows it, "2026" or "2027 so far" for the
  year in progress, so a report needs no wording of its own. `donor_file_by_year`, `donors_by_group_by_year` and
  `revenue_bridge_by_year` group by it. Copy `foundation__snapshot__person_fiscal_year.yml` and
  `_foundation__saved_queries.yml` again.

## 0.26.0

- **The build's settings are a table: `pocore__entity__build`** (foundation view `foundation__entity__build`, saved
  query `build_settings`): data-through date, engine version, report window, `holdout_pct`, `test_z` and the other
  test-planning settings, one row. Copy `foundation__entity__build.sql` / `.yml`.
- **`donor_group` on the fiscal-year table**: New, Returning (gave last year too) or Came back (Reactivated); null in a
  year they didn't give. Saved query `donors_by_group_by_year`. Copy `foundation__snapshot__person_fiscal_year.yml` and
  `_foundation__saved_queries.yml` again.
- **`bridge_step` on the fiscal-year table**: the dollar bridge in one column (up, same, down, stopped, new,
  came_back, and other for a refund in a year with no gift either side), so `fiscal_year_revenue_change` by step adds
  up exactly to this year's revenue minus last year's. Saved query `revenue_bridge_by_year`.
- **`years_since_first_gift` on the fiscal-year table** (0 = the first gift's year). `one_time_donors_by_cohort_year`
  groups by it and keeps the first gift's year onward.
- **Fix: test sizes count whole people.** `people_holdout` is `holdout_pct` of the segment rounded up and
  `people_test` the rest (they were fractions). `detectable_lift` moves slightly, and is null when the planning rate is
  0 or 1 (it was 0, which made a segment where everyone or nobody acts look testable).

## 0.25.0

- **Test planning is a table: `pocore__entity__segment`** (engine macro `pocore_sql__segment_planning`, foundation
  view `foundation__entity__segment`): one row per segment with its size, usual rates and detectable lift. It reads
  the client's `client_segments` model. It replaces pocore-insights' planning.py.
- **Breaking: no segment saved queries.** `_foundation__segments.yml` and the `segment_cust_*` saved queries are gone.
  A custom segment's settings move to its column in `client_segments.yml`: the label is the column's description, and
  `config.meta` holds `primary_kpi` and `primary_window_days`. Standard segments' settings are on the stage
  list. Copy `foundation__entity__segment.sql` / `.yml`, delete `_foundation__segments.yml` and your `segment_cust_*`
  saved queries. The saved query `segment_planning` reads the table.
- **Breaking: no "Start from" boxes.** Segments no longer carry the report checkboxes that make them up; delete `boxes`
  from your segments' meta. Test `pocore_segment_boxes_match` is gone.
- Saved query `new_donor_value_by_channel_all_years` is gone (the report no longer shows a value index). Delete it
  from your `_foundation__saved_queries.yml`.
- The insights settings' bands are `{label, value}` (no `sql`).
- **The month-ends test planning pools are one macro, `pocore_sql__planning_periods`**: the same dates for every segment
  with the same window (a segment with nobody in a month no longer reaches further back). The month-end table carries
  them for the report window: `is_planning_now`, `is_planning_recent`, `is_planning_same_season`. Copy
  `foundation__snapshot__person_month_end.yml` again.
- Worth of an extra success (`revenue_per_extra_donor`) is pooled over the recent month-ends (successes' revenue ÷
  successes − the rest's ÷ the rest), so the report's builder gives the same number; null when either side is
  empty. On demo-client values move by under 0.5%.
- `_foundation__metrics.yml` is gone: its 14 metrics moved to their home table's YAML (activity, gift, month-end
  snapshot). Names unchanged. Copy those three YAML files again and delete your `_foundation__metrics.yml`.

## 0.24.0

- **Fix: one first payment per recurring schedule.** When two payments share a schedule's first day, only the one
  with the lowest `gift_id` is `is_first_recurring_payment` / qualifying (gifts have dates, not times), so a sign-up
  can't count twice. The sign-up date doesn't change. Test `assert_one_first_payment_per_schedule`.
- Health checks' `real_gifts` renamed `non_refund_gifts`: "real gift" now means one thing everywhere (KPI-eligible,
  not a refund).
- **Fix: the date table covers every date in use.** `pocore__entity__date` also starts from the earliest event
  (touches, test assignments) and spend month, so MetricFlow's time spine can't miss spend or touches older than the
  first gift (test `assert_date_spine_covers_data`).
- **Fix: a blank `household_id` means none** (as SPEC says): blanks fall back to `person_id` like nulls.
- **Breaking: segment ids lose their `_v<N>` suffix.** `is_std_lapsed_v1` -> `is_std_lapsed` (and prospect, new,
  active, deep_lapsed, sustainer), `segment_std_lapsed_v1` -> `segment_std_lapsed`; client segments the same way
  (`cust_board_v1` -> `cust_board`). A standard rule changes only in an engine release (this CHANGELOG); to run two
  rules side by side, give the new one a descriptive id. Copy `_foundation__segments.yml` and
  `foundation__snapshot__person_month_end.yml` again and rename your `cust_*` columns and saved queries.
- **Breaking: organisations are in no standard segment.** New `pocore__entity__person.is_standard_segment_population`
  (not deceased and `person_type = 'individual'`) is what the `is_std_*` columns and the report's group builder start
  from; `is_segment_population` (organisations included) stays for a client's own segments. Organisations keep their
  stage. Fixture: D08 leaves `std_prospect`. Copy `foundation__entity__person.yml` again.
- **Health heuristics look at KPI-eligible gifts only.** `possible_duplicate_gifts` and
  `suspected_unlinked_recurring` (health check and the warn test) skip ineligible gifts: an employer's matching
  gifts repeat the same amount, often on the same day, by nature. Demo with matching gifts: 7,962 -> 93 suspects
  and 256 -> 14 duplicates (the rest were all matching gifts). The gifts relation passed to
  `pocore_sql__suspected_unlinked_recurring` now needs `is_kpi_eligible`.
- **Breaking: every finished table is named for its type.** `pocore__<type>__<grain>`, type one of entity,
  event, snapshot, cohort, interval, bridge, so the name says how a table may be used (DESIGN_pre_1_0.md §1); the
  client's foundation views follow (`foundation__<type>__<grain>`). Semantic model names don't change, so saved
  queries, MetricFlow queries and pocore-insights are unaffected.

  | was | now |
  |---|---|
  | `pocore__person`, `__experiment`, `__date` | `pocore__entity__person`, `__entity__experiment`, `__entity__date` |
  | `pocore__gift`, `__touch`, `__activity`, `__spend` | `pocore__event__gift`, `__event__touch`, `__event__activity`, `__event__spend` |
  | `pocore__person__month_end`, `__person__fiscal_year` | `pocore__snapshot__person_month_end`, `__snapshot__person_fiscal_year` |
  | `pocore__person__donor_age`, `__lead_age`, `__acquisition`, `__experiment`, `__sustainer_month` | `pocore__cohort__person_donor_age`, `__person_lead_age`, `__person_acquisition`, `__person_experiment`, `__person_sustainer_month` |
  | `pocore__channel__payback` | `pocore__cohort__channel_payback` |

  Internal: `pocore_entity__person` and `pocore_event__*` -> `pocore_base__*` (folder `2__base`, tag `pocore_base`).
  Upgrade: rename the client's `foundation__*` models to match (copy them from `integration_reference/` again) and
  drop the old tables and views from the `pocore` and `foundation` schemas.
- **Fix: refunds in a year with no gift now count.** `pocore__person__fiscal_year.amount_given` (and the
  same-period and last-year amounts) dropped a refund dated in a year the person didn't give, so
  `fiscal_year_revenue` ran above `eligible_gift_amount` and the dollar bridge didn't add up to net giving (demo:
  2025 +$6,555). Now it ties by fiscal year (test `assert_person_fiscal_year_ties_to_gifts`); `gave`, statuses and
  donor counts don't change. The yearly revenue, Lost revenue and the bridge's `stopped` change move by those
  refunds. Fixture: D09 gains a $10 partial refund in 2022.
- **Breaking: look-alike metrics renamed** so each name says what it counts. `givers` -> `qualifying_donors`
  (people with a one-time gift or a new monthly sign-up; `donors` counts any eligible gift), `new_monthly_signups`
  -> `first_monthly_payments` (gifts on the gift table; not `sustainers_started`). The `giving_by_month` saved
  queries' columns change with them. Copy `foundation__gift.yml`, `_foundation__saved_queries.yml` and
  `foundation__person__fiscal_year.yml` again.
- **Breaking: three month-end columns removed.** `first_gift_year` and `last_gift_year` (use the year of
  `first_gift_date` / `last_gift_date`: `first_gift_date__year` in MetricFlow) and `is_recurring_active` (it is the
  sustainer rule: use `lifecycle_stage = 'sustainer'`). Copy `foundation__person__month_end.yml` again; a client
  segment using `is_recurring_active` becomes `lifecycle_stage <> 'sustainer'` (or `=`).
- One numbering routine: `pocore_event__gift` takes `gift_number` and `previous_gift_date` from the event spine
  (the spine reads gifts from the input). No number changes (fixture: 33 tables 0 rows different; demo: 377,909
  gifts, 0 label differences).
- **Gifts point at the shape tables.** `pocore__gift` gains `fiscal_year` and `previous_month_end_date`, and the
  reference `foundation__gift.yml` makes them keys: `person_fiscal_year` (the person's fiscal-year row) and
  `person_month` (the month-end before the gift). So fiscal-year and month-end columns filter gift metrics:
  `donors` by `person_fiscal_year__movement_status`, `eligible_gift_amount` where `person_month__is_std_lapsed_v1`.
  Organisations have no fiscal-year rows (that table is individuals). Copy `foundation__gift.yml` again.
- **`household_id`** (optional in the `people` contract): the client's column when their people model has one,
  blanks and missing -> `person_id` (a household of one). On `pocore__person` and as a person dimension, for
  household counts (count distinct). Household-level stage stays a second run with `person_id` = household id
  (SPEC §6.0 rule 2). Copy `foundation__person.yml` from `integration_reference/` again.
- **Gift = one payment.** The `gifts` contract now fails the build when a source payment (`source_system`,
  `source_record_id`) arrives twice: conform combines split lines and removes duplicates. New health check
  `possible_duplicate_gifts` (warn): real gifts by the same person on the same day for the same amount, beyond the
  first. On the demo client it found 4,633, almost all the same payment from the CRM and the online giving system.
- **Breaking: organisations are in the segment population.** `is_segment_population` is everyone who isn't
  deceased (was individuals only), so the standard segments and a client's own include organisations; filter
  `person_type` to leave them out. Acquisition, cost per new donor and the fiscal-year donor journey stay
  individuals-only. pocore-insights reads `person__is_segment_population` instead of repeating the rule. Copy
  `foundation__person.yml` and `foundation__person__month_end.yml` from `integration_reference/` again.
- **Breaking: `stage_at_gift` is never null.** Where the person had no month-end row before the gift it now says
  why: `not_yet_on_file` (no record then: a first-time giver who just joined) or `before_history` (that month-end is
  before the snapshot history). A filter `stage_at_gift is null` matches nothing: use those labels. The same rule
  gives `pocore__activity.stage_before` (macro `pocore_sql__stage_before`). Other month-end columns reached through
  the month-end link (`person_month__...`) are still null for those two groups: filter them with `= true`, never
  `= false`. Copy `foundation__gift.yml` and `foundation__activity.yml` from `integration_reference/` again.
- **The event spine: `pocore__activity`** (from `pocore_event__activity`), one row per event of any type with shared
  columns (`activity_id` = `<type>:<source_id>`, `person_id`, `activity_date`, `activity_type`, `source_id`, `amount`,
  `is_counted`) and sequence labels computed once for every type: `activity_number`, `previous_same_type_date`,
  `days_since_previous_same_type`, `days_since_last_gift`, and the look-ahead outcomes `next_gift_date`,
  `days_to_next_gift`, `days_observed`. Types today: gift, and experiment_assignment when that input is on. Each
  type's detail stays in its own table (gifts: `pocore__gift`); nothing reads the spine yet, and every existing table
  is unchanged. A test proves the spine's gift labels equal `pocore__gift`'s. DESIGN_pre_1_0.md §2.
- **Touches (optional input `touches_model`)**: every contact with a person, one row per touch (`touch_id`,
  `person_id`, `touch_date`, `touch_channel` from a fixed list: email, mail, call, sms, event, petition; `direction`
  outbound or inbound; `campaign`; lineage). Only touches that happened: conform drops bounces, failed sends and
  no-shows; email opens are not touches. New tables `pocore_event__touch` / `pocore__touch` (contract columns), and
  each touch is on the spine with `activity_type` = its channel, so "days since the last gift" and "next gift within
  N days" work for every channel. Without `touches_model` nothing about touches is built. Demo client: 6.8M
  touches from five sources; the spine (7.2M rows) builds in about 4 seconds on BigQuery.
- **The spine in the semantic layer.** `pocore__activity` gains `previous_month_end_date` (the month-end before the
  event's month, as `stage_at_gift` uses). New reference files `foundation__activity` (semantic model `activity`)
  and `foundation__touch` (semantic model `touch`, copy only with `touches_model`). Activity links to the person,
  to the month-end row before the event (`person_month__lifecycle_stage`, `person_month__is_std_lapsed_v1`, ...),
  to the gift for gift rows (`gift__...`), and to the touch detail through the shared key (`activity__campaign`,
  `activity__direction`). Metrics are counts only (`activities`, `activity_people`, `activities_observed_30d` /
  `_90d`, `activities_followed_by_gift_30d` / `_90d`) plus the rates `followed_by_gift_rate_30d` / `_90d`; money
  stays on the gift metrics. New saved query `contact_response_by_month`. Copy `_foundation__metrics.yml`,
  `_foundation__saved_queries.yml` and the new files from `integration_reference/`.
- **Contact pressure on the month-end rows** (optional): with `touches_model`, list channels in
  `module__touches.channels` and `pocore__person__month_end` gains, per channel, `<channel>_count_3m`,
  `<channel>_count_12m` (touches in the 3 / 12 calendar months ending at the month-end) and
  `days_since_last_<channel>`, for segments such as "lapsed and not mailed in 12 months". A channel's history starts
  at `module__touches.coverage_start.<channel>` or its earliest touch; before that (for counts: unless the whole
  window is after it) the columns are null, never 0. Add a `dimension:` line per column to your
  `foundation__person__month_end.yml` (they depend on your channels, so the reference file can't list them).
- **Breaking: the macro `pocore_engine_config__default_kpi_eligible` is gone.** Which gifts count is conform's
  decision, so conform now writes `is_kpi_eligible` and `exclusion_reason` as plain SQL. The contract doesn't change.
  To move, replace the macro call with the condition it stood for, `gift_category in ('cash', 'pledge_payment', 'daf')`
  (the suggested default, SPEC §6.2), plus your own rules. If you passed a literal such as `'cash'`, the call was
  always true: write `true`, or the condition on your `gift_category`.
- **Breaking: no per-person `acquisition_cost`.** Cost per new donor is always the channel's fiscal-year spend ÷ its
  new donors that year. Clients rarely know cost per person, and when some people in a channel had their own cost
  the spend was still shared over all of them, so a channel's costs added up to more than it spent. Removed:
  `acquisition_cost` from the `people` contract, `pocore_entity__person` and `pocore__person`, and
  `pocore__person__acquisition.allocated_cost` (`acquisition_cost` there is now the allocation). To move: load a
  vendor paid per sign-up as spend (rate × sign-ups for that channel and fiscal year). An `acquisition_cost` column
  left on your people model is copied as a client column and not used for cost. Copy
  `foundation__person.yml` and `foundation__person__acquisition.yml` from `integration_reference/` again.

- `stage_tenure_band`'s first band is now **Entered this month** (was "Joined this month", wording borrowed from group
  membership). A filter on the old label matches nothing: change it.
- File age: `pocore__person__month_end` gains `days_since_created` (days from `people.created_at` to the month-end),
  for prospects by how long they have been in the file (`lifecycle_stage = 'prospect' and days_since_created <= 90`).
  No band yet. Only meaningful where `created_at` is a real sign-up date. Copy `foundation__person__month_end.yml`
  from `integration_reference/` again for the dimension.
- The next gift as survival data. `next_gave_date` now looks 1095 days ahead (it stopped at 365 for the report's old
  "When they gave" bars, removed in 0.11.0), and `pocore__person__month_end` gains `days_to_next_gift` and
  `days_observed` (days to as_of, at most 1095): time to the event plus how long we watched, so a null means "not in
  days_observed days". Rows whose next gift is 366-1095 days away now have a `next_gave_date` (43 rows on the test
  project); nothing else changes. The month-end descriptions now say which columns are features and which are
  targets (leakage).
- One name for the month-end: the internal rollups' `snapshot_date` (lookback) and `anchor_date` (lookahead) are now
  `month_end_date`, as on the finished tables. Only matters if you query `pocore_internal` directly. No number changes
  (test project compared row for row).

## 0.23.0

- **Breaking: the standard segments are engine columns.** `pocore__person__month_end` gains `is_std_prospect_v1`,
  `is_std_new_v1`, `is_std_active_v1`, `is_std_lapsed_v1`, `is_std_deep_lapsed_v1` and `is_std_sustainer_v1`, and
  `pocore__person` gains `is_segment_population` (individuals who aren't deceased). Same values as the reference's
  `standard_segments`, which is gone: it was engine logic clients copied and never edited, and on BigQuery every
  segment query paid for a join to it on a text key (about 450 MiB a query at 144k people; now about 100 MiB). The
  `segment_std_*` saved queries and pocore-insights are unchanged (`person_month__is_std_*_v1` still resolves). To move:
  1. Delete your `standard_segments.sql` / `.yml` (and drop the table from your warehouse).
  2. Copy `foundation__person.yml` and `foundation__person__month_end.yml` from `integration_reference/` again (or add
     the `is_segment_population` and `is_std_*_v1` dimension lines to your copies).
  3. In `client_segments`, start from `foundation__person__month_end` instead of `standard_segments` and use
     `people.is_segment_population` (the test project's `client_segments.sql` shows how).
- Test planning is one MetricFlow query for all segments (pocore-insights `planning-one-query`); SPEC §3.1 says so,
  and a segment's `where` must be exactly `{{ Dimension('person_month__<column>') }} = true`.
- Simpler engine, no number changes (every table compared row for row on the test project):
  - Removed columns nothing read: `pocore__person__fiscal_year` loses `is_deceased`, `region`, `acquisition_channel`,
    `acquisition_theme`; `pocore__person__donor_age` loses `acquisition_channel`, `acquisition_cost`;
    `pocore__person__lead_age` loses `acquisition_channel` (reach them through the person entity, as the saved queries
    do). The internal lookback loses its six person attribute columns.
  - `pocore_movement__person__year` is folded into `pocore__person__fiscal_year` (drop the table from your warehouse).
  - Payback and donor age read their donors from `pocore__person__acquisition`; the lookback marks each gift's windows
    once (348 -> 260 lines); repeated `as_of` filters, dead macro branches (`pocore_columns__person`, measure `name` /
    `adds_up`, text-value bands, open-ended clamp) and the 0.21.1 `rollups` guard are gone.

## 0.22.0

Less engine code, segments move to the client's project, and new additive columns. **Breaking:** the segment module
is retired (last entry) and the `rollup_*` columns are removed.
- Removed the unused macro `pocore_helpers__check_bands`.
- Removed migration guards from before 0.21: `split_by`, `module__segment.standard_splits` / `group_sets`,
  `kpi_windows_days`, `baseline_breakdowns`, `people_extra_columns`, `gifts_extra_columns`,
  `acquisition_channel_bands`. Top-level vars among them are now ignored; module settings still stop the build as
  unknown settings. The 0.21 guards (group → segment) stay for one more release. From now on a guard lasts one release.
- Removed custom rollups (var `rollups`, macros `pocore_client_config__rollups` and `pocore_sql__rollup`, the
  `rollup_*` columns): no client used them, and the engine's standard as-of-month-end columns cover the common cases.
  Setting `rollups` stops the build with a message for one release. A giving-based column every client needs is
  added to the engine as a standard column instead.
- Engine folders say what they hold: `models/4__foundation` is `models/4__finished`; modules sit directly under
  `5__modules/` (no `required/` / `optional/`: all are built, experiment when it has test lists); each module's
  `foundation/` and `certified/` folders are one `finished/` folder. Same tables, same schemas. The tag
  `pocore_certified` is gone: `pocore__person__segment` and `pocore__person__segment__term` are tagged
  `pocore_finished` like the other pocore__* tables.
- `pocore__segment`'s SQL is in the model itself (macros `pocore_sql__segment_summary` and
  `pocore_sql__primary_choices` removed).
- Reference semantic YAML (`integration_reference/foundation__person__month_end.yml`), additive: 19 more
  person-month dimensions (gift counts, giving totals, largest/last gift, days since, first/last gift dates) and
  metrics `snapshot_started_monthly_{30,90,180,365}d` and `snapshot_revenue_squared_{30,90,180,365}d`. These let
  test-planning numbers be worked out from MetricFlow queries (DESIGN_serving.md). Clients who copied the file can
  copy it again; nothing existing changed.
- From the PO Benchmarks list (REPORTING_METRICS.md), additive, no existing number changes:
  - `pocore__person__acquisition` gains `days_to_first_gift` (created date to first gift), `time_to_first_gift_band`
    (engine band: Gift before sign-up, Same day, 1 - 30 days, ... 2 years+) and `has_gift_history` (created on or
    after the earliest first gift in the data). Mostly "Same day" means the client's created date is the day a gift
    was entered, not a sign-up date: check before reporting time to first gift or lead conversion.
  - New table `pocore__person__lead_age` (cohort module): one row per lead x 3, 6, 12, 24, 36, 60 months since
    sign-up, with `converted` and `is_observed`. A lead is an individual created before any gift.
  - Reference YAML: new `foundation__person__lead_age` (.sql + .yml; metrics `leads`, `leads_observed`,
    `leads_converted`, `lead_conversion_rate`), metric `new_donor_count` and the new acquisition dimensions, saved
    queries `lead_conversion_by_age`, `time_to_first_gift_by_year` and `new_donor_value_by_channel_all_years`.
    A client who copies the new saved-queries file must also copy `foundation__person__lead_age`.
- Segments as saved queries (DESIGN_serving.md, step 3): new `integration_reference/_foundation__segments.yml`, one saved
  query per standard segment, named `segment_<id>`, whose `where` is the segment and whose `config.meta` gives
  `primary_kpi` / `primary_window_days`. Clients add their own the same way (the test project's are in
  `integration_tests/models/_segments.yml`). pocore-insights works out test planning from these instead of reading
  `pocore__segment`. Reference YAML also gains the dimensions `started_monthly_<N>d` and `retained_<N>d`.
  The engine's segment module is unchanged for now: the segments live in both places until it retires.
- Segments as columns (SPEC §6.7): a segment is a true / false column at person x month-end. New reference model
  `standard_segments` (.sql + .yml, copied whole: `is_segment_population` and `is_std_*`); a client's own go in their
  `client_segments`. The `segment_<id>` saved queries now just point at the column. SPEC §6.7 "Extending po_core":
  where a new fact goes, and the rules for a client model at an engine grain (same key, reads `foundation__*`, as of
  the month-end, downstream only); a person-grain `client_people` column groups cohort metrics the same way.
- Stage tenure, additive (no existing number changes): `pocore__person__month_end` gains `previous_lifecycle_stage`,
  `stage_entered_month_end`, `months_since_stage_entered`, `stage_tenure_band` (new engine band: Joined this month,
  1 - 2 months, 3 - 5 months, 6 - 11 months, 1 - 2 years, 2 years+) and `is_stage_entered_before_data` (the stage
  started before the first month-end the engine looks at: how long is a minimum). Count who entered a stage with
  `months_since_stage_entered = 0`. Reference YAML gains the four as person-month dimensions; clients who copied
  `foundation__person__month_end.yml` copy it again.
- **Breaking: the segment module retired** (DESIGN_serving.md, "Done"). Segments are columns in your project and test
  planning is worked out by pocore-insights from them, so the engine no longer builds `pocore__segment`,
  `pocore__segment__test_option`, `pocore__person__segment`, `pocore__person__segment__month_end`,
  `pocore__person__segment__term`, `pocore_segment__baselines__month` or `pocore_segment__power` (drop them from your
  warehouse), and the reference no longer has `foundation__segment`, `foundation__segment__test_option` or
  `foundation__person__segment__month_end` (delete your copies). To move:
  1. Copy `standard_segments.sql` / `.yml` and `_foundation__segments.yml` from `integration_reference/`.
  2. Each custom segment becomes an `is_cust_<name>_v1` column in your `client_segments` model (SPEC §6.7; the test
     project's `client_segments.sql` shows how) and a `segment_cust_<name>_v1` saved query with `config.meta`
     `primary_kpi`, `primary_window_days` and, if it had them, `boxes`.
  3. Delete `module__segment` from `dbt_project.yml` (the build stops while it's there, saying all of this). Its
     settings moved: `alpha` to `module__experiment`; `power`, `baseline_recent_anchors`,
     `baseline_instability_threshold`, `max_plausible_relative_lift` to `module__insights`; the first number of
     `baseline_lookback_months` to `module__insights.baseline_typical_months`; `summary_holdout_pct` and
     `summary_default_window_days` are `module__insights.holdout_pct` and `window_days`; `holdout_grid` and
     `tenure_bands_months` are gone.
  - `pocore_report__settings` no longer returns `segment_boxes`, and its settings gain the planning settings.
  - `pocore_admin__health` loses the `empty_segments` row (pocore-insights warns instead).
  - `foundation__experiment.segment_id` is a plain dimension (there's no segment entity any more).
  - The analyses `pocore_segment_explorer` and `pocore_segment_at_a_time` are gone.
  - Needs pocore-insights 0.20.0 or later (it reads the new settings and the boxes from meta).
- Docs match the engine: SPEC, STUDY_GUIDE (nine sessions), MEASURES, VISION and the explore steps rewritten for
  segments as columns, saved queries and the retired segment module.

## 0.21.0

**Breaking.** The package now ships tables, not the semantic layer (DESIGN_foundation_semantic.md, "Revision
2026-12-14"). Every dbt problem since 0.20 came from semantic YAML inside a package (dbt#16142 on Core, Fusion's
`DependencyNotFound` for client metrics and saved queries, Jinja-switched saved queries, client columns on a second
people model). The semantic YAML now lives in the client's project, copied from `integration_reference/`.

**Renamed: the engine's tables are `pocore__*`, in schema `<yours>__pocore`**

| 0.20 | 0.21 |
|---|---|
| `pocore_foundation__<grain>` (schema `pocore_foundation`) | `pocore__<grain>` (schema `pocore`) |
| `pocore_foundation__group`, `__group__test_option`, `__person__group__month_end` | `pocore__segment`, `pocore__segment__test_option`, `pocore__person__segment__month_end` |
| `pocore__person__group`, `pocore__person__group__term` | `pocore__person__segment`, `pocore__person__segment__term` |
| `pocore_group__power`, `pocore_group__baselines__month` (internal) | `pocore_segment__power`, `pocore_segment__baselines__month` |

Not the same tables as 0.19's `pocore__group`, `pocore__group__test_option` and `pocore__channel__payback` (summaries,
removed in 0.20): the names are reused for the new tables.

**Renamed: group is segment, all the way down.** Config `module__segment: segments:` (was `module__group: groups:`;
the old keys stop the build), an experiment test's `segment_id` (was `group_id`), columns `segment_id`,
`segment_label`, `segment_source` ..., semantic models and entities `segment`, `segment_test_option`,
`person_segment_month_end` (MetricFlow names: `person_segment_month__segment` ...). `group` was also a reserved word in
BigQuery, which broke `mf validate-configs` with warehouse checks. Unchanged: `min_group_size` (the report's
small-cell threshold).

**New: client columns are copied into the engine's tables.** Every non-contract column of your people model goes into
`pocore__person`, every non-contract gift column into `pocore__gift`, with its own name. A clash with an engine
column stops the build.

**Reference YAML changes** (all of it is new: copy `integration_reference/` into your project, e.g. `models/foundation/`)

- One `foundation__<grain>.sql` view (`select * from ref('pocore__<grain>')`, materialized as a view) and one
  `foundation__<grain>.yml` (semantic model, entities, dimensions, metrics) per engine table, plus
  `_foundation__metrics.yml` and `_foundation__saved_queries.yml`. Semantic model, metric and saved query names are
  unchanged apart from segment above. Copy only the pairs for modules you use (no experiment lists: leave out
  `foundation__experiment` and `foundation__person__experiment`).
- Never change a copied `.sql`. Your own column lines go at the end of `columns:` in `foundation__person.yml` /
  `foundation__gift.yml`; your own metrics, saved queries and models in your own files.

**Client project changes**

1. `module__group` -> `module__segment`, `groups` -> `segments`; any experiment test's `group_id` -> `segment_id`.
2. Copy `integration_reference/` (above). Move each `dimension:` line from your conform model's semantic model into
   your `foundation__person.yml` / `foundation__gift.yml`, and delete that semantic model.
3. Your own saved queries and metrics on engine metrics now work (0.20.1's known limit is gone).
4. `run.sh`: no dbt Core parse needed before `mf`; run `mf validate-configs` without `--skip-dw`.
5. Drop the old tables (BigQuery: kept 7 days after a drop):
   ```sql
   drop schema if exists `<project>.<yours>__pocore_foundation` cascade;
   drop table if exists `<project>.<yours>__pocore.pocore__person__group`;
   drop table if exists `<project>.<yours>__pocore.pocore__person__group__term`;
   drop table if exists `<project>.<yours>__pocore_internal.pocore_group__power`;
   drop table if exists `<project>.<yours>__pocore_internal.pocore_group__baselines__month`;
   ```

**Compatibility promise from here:** patch releases only add. A rename adds the new column and deprecates the old one
for a release. A table's grain never changes (a new table instead). Removals and changes of values or meaning come
after a deprecation release, in a minor release, under "Breaking" here.

## 0.20.1

Additive, no client changes.

- `pocore_foundation__person__acquisition` gains `first_gift_date` (its time dimension), `first_gift_band`,
  `first_monthly_month` / `first_monthly_year` and `is_paid_acquisition`: person-level, so year and month tables
  (fiscal-year journey, monthly-donor months) can filter by them through the person.
- Metrics: `new_donors_with_cost`, `total_acquisition_cost`, `average_acquisition_cost` (cost per new donor; filter
  `started_monthly` for monthly donors), `sustainer_average_gift`, `sustainer_revenue_per_observed` (running sum over
  `month_number` = monthly-donor value to date).
- Known Fusion limit: a client project's own saved queries can't use the engine's metrics (`DependencyNotFound` at
  build). Query them with `mf query` instead.

## 0.20.0

Every number now comes from the foundation tables through MetricFlow (DESIGN_foundation_semantic.md, steps 1-4).
Needs dbt v2 (Fusion) to build; MetricFlow (`mf`) and pocore-insights >= 0.18 read it through a dbt Core parse.

**Removed tables, and what replaces them**

| Removed | Use instead |
|---|---|
| `pocore__year`, `pocore__cohort__year` | saved queries `donor_file_by_year`, `donor_movement_by_year`, `one_time_donors_by_cohort_year`; `fiscal_year_*` metrics |
| `pocore__person__year` | `pocore_foundation__person__fiscal_year` |
| `pocore__cohort__age` (+ `__breakdown`), `pocore__cohort_month__age`, `pocore_cohort__first_gift__age`, `pocore_cohort__sustainer__age` | `new_donor_value_by_age`, `monthly_donor_retention` (+ `_by_year`, `_and_channel`); `pocore_foundation__person__donor_age`, `__person__sustainer_month` |
| `pocore__channel__payback` | `pocore_foundation__channel__payback`, saved query `channel_payback` |
| `pocore__group`, `pocore__group__test_option` | `pocore_foundation__group`, `pocore_foundation__group__test_option` |
| `pocore__group__month`, `pocore_group__flows__month` | `snapshot_*` metrics by `person_group_month__group` (the group entity); membership in `pocore_foundation__person__group__month_end`, terms in `pocore__person__group__term` |
| `pocore__experiment` | `pocore_foundation__experiment`, saved query `experiment_results` |
| `pocore_export__insights_*` | saved queries and metrics; settings from the macro `pocore_report__settings` |

**Client project changes**

- `people_extra_columns`, `gifts_extra_columns`, `acquisition_channel_bands`: removed (the build stops and says so).
  Put the columns, and any bands as a `case`, in your conform models; the engine reads them as they are (no `attr_` prefix).
  Group rules and `rollups[].where` use the plain names.
- A client column used in `module__insights.dimensions` needs a `dimension:` line on your conform model's semantic model.
- `module__movement` / `module__cohort` settings: removed (always built).
- Optional `acquisition_cost` column on people.
- Run `dbt parse` with dbt Core before `mf validate-configs`: Fusion's manifest keeps saved queries switched off with a
  Jinja `enabled` (e.g. `experiment_results` with no test lists).
