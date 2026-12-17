# po_core: spec

The contract, the rules and the definitions. Everything else is in the code: columns in `models/*/_schema.yml`,
settings in `dbt_project.yml` and `macros/client_config/`, history in `CHANGELOG.md`.

## 1. What po_core is

A dbt package that turns a nonprofit's people and gifts into tested facts. The client writes conform models; the
engine does the same maths for every client; numbers come out through MetricFlow so anyone can rerun them.

```
client conform models -> 1__input (contract checks) -> 2__base -> 3__rollup -> pocore__<type>__<grain>
  -> client's foundation__<type>__<grain> views + semantic YAML, copied from integration_reference/ and owned by the client
```

- The engine ships SQL only. Metrics and saved queries live in the client's copy of `integration_reference/`. There are no summary tables: a report, BI tool or agent runs a saved query.
- Finished tables and admin go to schema `pocore`; everything else to `pocore_internal` (visible, unsupported, may
  change in any release). Clients read `pocore` only, through their `foundation__*` views.
- A failed contract test skips everything downstream. Rules are dbt tests, not `constraints:`. Every contract
  column must be used by some fact or measure.

## 2. Configuration

Under `vars: po_core:` in the client's `dbt_project.yml`. Defaults in the engine's `dbt_project.yml`; module
settings and their defaults in `macros/client_config/pocore_client_config__module.sql`.

| var | default | what |
|---|---|---|
| `people_model`, `gifts_model` | `people`, `gifts` | the client's conform model names (not paths) |
| `spend_model` | null | acquisition spend; turns on cost per new donor and payback |
| `experiment_assignments_model` | null | test lists; turns on the experiment module |
| `touches_model` | null | contacts; turns on touch tables and touch types on the spine |
| `finance_totals_model`, `finance_tolerance_pct` | null, 1 | finance revenue per fiscal year, for `finance_match` |
| `fiscal_year_start_month` | 1 | 1 = calendar year; FY named by the year it ends in |
| `snapshot_lookback_months` | 72 | calendar months of month-end rows (history before still counts) |
| `recurring_active_days` | 45 | a recurring payment this recent = sustainer; must be < 90 |
| `revenue_cap` | 1000 | per-person cap on `revenue_<N>d`; null fails the build |
| `as_of` | yesterday | tests only: freezes "today" |
| `module__cohort`, `__experiment`, `__touches`, `__insights` | `{}` | write only what you change; unknown keys fail |

- `as_of` = data through = the build day minus one. Nothing dated later enters the engine (reconciliation still
  counts it). Report periods are query filters; past month-ends stay in the tables, so nothing re-runs "as of" a date.
- Modules: movement and cohort always build. Experiment builds only with `experiment_assignments_model` and
  `enabled` not false. Insights is settings (`module__insights`) for test planning and the build table. Switching a module off
  doesn't drop its old tables. Nothing outside a module may `ref()` into it.
- The client controls schema, alias, materialization and database from `models: po_core:`. Engine model files
  set only `enabled`. Select engine models with `tag:pocore`.

## 3. The contract

Columns, types and tests per input: `models/1__input/_schema.yml`. These are the rules conform must meet.

**People**
- One kind of person per client, chosen once in conform: individuals, or households (`person_id` = household id).
  The engine doesn't know which. Both views = two runs on two conform outputs, never one mixed table.
- Prospects are included. `created_at` is required: nobody has a month-end row before it.
- `person_id` is stable between runs. Conform applies the CRM's merge map to every input carrying a person id
  (gifts, test lists, touches). An unmapped merge silently drops people from tests.
- `person_type` is `individual` or `organization`. Organisations get a stage and client segments; acquisition,
  donor age, lead age, sustainer months, payback, the fiscal-year snapshot and standard segments are individuals only.
- `household_id` is optional; null, blank or missing = `person_id`. It is today's membership, for counts only.
- `region`, `acquisition_channel`, `acquisition_theme` are current values. Allowed because they rarely change and not
  because of giving. Never add a field that changes because of giving (donor status, major-donor flag, stage).
- `acquisition_channel_group` is required: the client's reporting group for `acquisition_channel`, one group per
  channel (tested), a handful of groups. Conform writes it, usually a `case` on the channel; a client with few clean
  channels sets it to `acquisition_channel`. The standard report shows channel mix, gift size and sustainer value
  by group.
- Any other column is the client's own: copied unchanged onto `pocore__entity__person`, nowhere else. A name that
  clashes with an engine column fails the build. Bands on client data are a `case` in conform.

**Gifts**
- One row = one hard-credit payment. Conform combines split lines and removes source duplicates;
  (`source_system`, `source_record_id`) is unique. Soft credits are not gifts.
- Conform labels, never drops revenue. Rows that shouldn't count get `is_kpi_eligible = false` and an
  `exclusion_reason` (null exactly when eligible). Suggested default: `cash`, `pledge_payment`, `daf` count.
  Cross-client benchmarks recompute eligibility from `gift_category` and ignore the flag.
- Pledges are not gifts; their payments are (`pledge_payment`). Matching gifts belong to the matching organisation.
  DAF gifts belong to the recommending individual.
- Refunds are their own rows: `is_refund = true`, negative amount, dated when refunded. Every other row is positive.
  Removing a fully refunded gift and its refund together before the engine is the client's choice; partial refunds
  always arrive as refund rows.
- `gift_type` is `one_time` or `recurring`; recurring rows need `recurring_schedule_id`. Derive `gift_type` from
  the CRM's most reliable signal, not from whether a schedule id is present.
- One reporting currency. `gift_date` is the client's local date (convert before truncating).
- Any other column is the client's own: copied onto `pocore__event__gift`, same clash rule.

**Optional inputs** (each turns something on; none changes the required columns)
- Spend: one row per month × channel (vendor optional, `unspecified` when null). `channel` is spelled as in
  `acquisition_channel`. A vendor paid per sign-up is loaded as spend; there is no per-person cost.
- Experiment assignments: one row per test × person, `arm` test or control, `assigned_date` = the day the list was
  drawn. Two arms only. The client's tool draws the list; the engine never assigns.
- Touches: one row per contact that happened (no bounces, failed sends, no-shows, opens). `touch_channel` from the
  fixed list in `pocore_engine_config__touch_channels`; `direction` outbound or inbound.
- Finance totals: (`giving_year`, `finance_revenue`).

**Conform or engine?** Would two clients do it differently because their source systems differ? Conform. Would they
get different answers to the same question? Engine. Conform holds no business rules; the engine knows no source system.

## 4. Table types and naming

| type | a row exists because | may be summed? |
|---|---|---|
| entity | the thing exists | count rows only |
| event | something happened | yes, over time |
| snapshot | the calendar reached a date | count rows; never sum across dates |
| cohort | an anchor date happened; rows measure age since it | count rows; outcomes from the anchor |
| interval | a state held between two dates (reserved) | no: a join path |
| bridge | two things linked many-to-many (reserved) | no: a join path |

Names: finished `pocore__<type>__<grain>`; client views `foundation__<type>__<grain>`; internal
`pocore_<input|base|rollup>__<grain>`; admin `pocore_admin__<name>`; macros `pocore_<kind>__<name>`; the client's
own model at an engine grain `client_<thing>`. Semantic model names stay short (`person`, `person_month`, `gift`).

Finished tables:
- entity: `person` (one per person), `date` (day; MetricFlow's time spine, covers every date in use),
  `experiment` (one per configured test; experiment module).
- event: `gift` (every gift and refund to `as_of`, eligible or not), `activity` (the spine, §5), `touch`
  (with `touches_model`), `spend` (month × channel × vendor; no rows without spend).
- snapshot: `person_month_end` (person × month-end, as-of facts and outcomes), `person_fiscal_year` (individual ×
  fiscal year, movement).
- cohort: `person_acquisition` (new individual donor), `person_donor_age` (new donor × age), `person_lead_age`
  (lead × months since sign-up), `person_sustainer_month` (sustainer × month since start), `channel_payback`
  (channel × recruiting year), `person_experiment` (person × test).

## 5. The event spine

`pocore__event__activity` holds one row per event of any type: gift, experiment assignment, and one type per touch
channel. Shared columns only; each type's detail stays in its own table, joined on `source_id`.
`activity_id` = `<type>:<source id>`, the same on every rebuild. `amount` is null for events with no money. Each
type sets `is_counted` (gifts: eligible and not a refund; other types: always). Sequence labels are computed once,
here, over counted rows: number per person and type, previous date of the same type, days since the last counted
gift, next counted gift and `days_observed`; same-day gifts are neither before nor after. `pocore__event__gift`
takes `gift_number` and `previous_gift_date` from the spine. `previous_month_end_date` is the month-end before the
event's month; `stage_before` is the stage there, never null (`not_yet_on_file` or `before_history` when there is
no row). A new event type is a new input and detail table, never a change to the spine or to gifts. Spend is not on
the spine (not tied to a person).

## 6. Metric rules

1. Amounts live on events. Every number has one definition.
2. Entity, snapshot and cohort tables carry only counts of their own rows and outcomes measured from the row's date.
3. Interval and bridge tables carry no metrics, except durations on an interval, with censoring.
4. A ratio's two parts accept the same slices and cover the same time. A dateless entity count is not a denominator
   for a dated numerator: use a snapshot count.
5. Cumulative (rolling) metrics only on events.
6. Shape columns filter event metrics through keys on the event (`person_fiscal_year`, `person_month`). Don't copy
   event totals onto shapes as metrics.
7. Pre-compute only what the semantic layer can't: per-person state as of a date, business rules (stage, segments),
   outcomes with censoring. MetricFlow counts, sums, filters and groups; the engine works out facts that need a
   person's own history.
8. Metric names say what they count.

A value worked out per segment, test or channel (testable, the readout, the payback month) is a dimension of that
entity, never a metric. One exception to rules 1 and 6: `person_fiscal_year` carries each person's giving this year
and last year, because the dollar bridge (`fiscal_year_revenue_change` split by `bridge_step`) needs both on one row. A test ties
`fiscal_year_revenue` to the gift metric.

## 7. Definitions

**Gifts**
- Real gift: KPI-eligible and not a refund. As-of facts and outcomes use eligible gifts only; sums are net of refunds.
- Qualifying gift (counts for `gave`): a real gift that is one-time, or the first real payment of its recurring
  schedule (a sign-up). One first payment per schedule: same-day ties go to the lowest `gift_id`. Routine
  payments and upgrades don't qualify.
- First gift: the person's first real gift. Reactivation gift: a real gift more than 365 days after the previous one.
- A gift in a window that is refunded after the window still counts as given.

**As of a month-end** (`pocore__snapshot__person_month_end`, column list in `pocore_columns__person_month_end`)
- Uses only eligible gifts dated on or before the month-end. Rows: the month-ends on or before `as_of` within the
  last `snapshot_lookback_months` calendar months, from the person's `created_at`. Lifetime values use all history.
- Recency ignores refunds: a person whose only gift was refunded keeps their stage.
- `is_new_donor`: first gift ≤ 90 days ago. `is_reactivated`: a reactivation gift ≤ 365 days ago.
  `gave_prior_year_not_ytd`: calendar-year LYBUNT. `net_giving_ytd`, `_prior_year`: calendar years.
- Lifecycle stage, exactly one per person per month-end, first match wins (days = month-end minus date):

  | stage | rule |
  |---|---|
  | `sustainer` | a recurring payment in the last `recurring_active_days` |
  | `new` | first gift ≤ 90 days ago |
  | `active` | last gift ≤ 365 days ago |
  | `lapsed` | last gift 366–730 days ago |
  | `deep_lapsed` | last gift > 730 days ago |
  | `prospect` | no gift yet |

  Thresholds are engine constants, the same for every client. Different thresholds are a client segment.
- Stage tenure: `months_since_stage_entered` (0 = entered at this month-end: use it to find who entered);
  `is_stage_entered_before_data` = the run starts at the first month-end and the person existed before it.
- `stage_at_gift`: the stage at the month-end before the gift's month (as `stage_before`, §5). Engine bands:
  `pocore_engine_config__bands`.

**Outcomes after a month-end** (the same row, looking ahead; targets, never features or segment rules)
- Window A = month-end: `(A, A + N days]`. Denominator = everyone in the group at A.
- N is fixed: 30, 90, 180, 365 (`retained`: 90, 180, 365). Columns: `gave_<N>d`, `started_monthly_<N>d`,
  `retained_<N>d`, `revenue_<N>d`, `revenue_uncapped_<N>d`, `is_complete_<N>d`. Descriptive only: `gave`,
  `revenue_uncapped`, `is_complete` at 730 and 1095 days, and `next_gave_date` / `days_to_next_gift` (first
  qualifying gift within 1095 days) with `days_observed` (to `as_of`, at most 1095): a null means "none in
  `days_observed` days", not "never".
- `gave`: a qualifying gift. `started_monthly`: a schedule's first payment. `retained`: a recurring payment in the
  last `recurring_active_days` of the window. `revenue_<N>d`: net eligible revenue, all gift types, floored at 0 and
  capped at `revenue_cap`; `revenue_uncapped_<N>d` is not floored or capped.
- An incomplete window (`is_complete_<N>d` false) is partial: never pooled, never reported as final.
- KPI rule: a test KPI has one person per denominator unit and is a rate (`gave`, `started_monthly`, `retained`)
  or a capped mean (`revenue_per_donor`). Averages, medians and survival curves are descriptive only.

**Fiscal year** (`pocore__snapshot__person_fiscal_year`): individuals, from the year they first appear (created or
first gift) to the current year, which is partial (`is_partial_year`; `fiscal_year_label` reads "2027 so far"). A giving year has a real eligible gift;
refunds in other years still count in `amount_given`. `movement_status` in a giving year, by years since the previous
giving year: none or 5+ `New`; 2–4 `Reactivated`; 1 then by the gap before that: none or 5+ `Second year`, 2–4
`Reactivated - second year`, 1 `Continuing`. In a non-giving year: gave last year `Lost`, earlier `Not giving`,
never `Never given`. Same period = up to `as_of`'s date moved into that year.

**Cohorts**
- Acquisition: new individual donors by fiscal year of first gift; channel null = `unknown`. Cost per new donor =
  the channel's spend that fiscal year ÷ its new donors that year. Spend with no new donors is not allocated.
- Donor age: window `[first_gift_date, first_gift_date + age)`, net of refunds, all types. Capped value: at the 95th
  percentile (nearest rank) of observed donors above $0, per cohort year and age.
- Lead age: a lead is an individual with no gift on or before `created_at`. Converted = first gift in the window.
  `has_gift_history` false = created before the gift data starts: conversion unknown.
- Sustainer month: month 1 = calendar month of the first recurring payment (restarts keep it); recurring payments
  only, net of recurring refunds. Survival and LTV at month N divide by sustainers who have reached N
  (`is_observed`); never extrapolated.
- Payback: donors with a cost. A month counts only when every donor in the row has reached it; payback month = the
  first such month where raised per donor ≥ cost per new donor. Keeping costs are not subtracted.

**Experiments** (`pocore__cohort__person_experiment`, `pocore__entity__experiment`)
- Same outcome definitions, anchored on `assigned_date` instead of a month-end. Measures: `gave`,
  `started_monthly`, `retained`; revenue reported alongside.
- Pre-registered in `module__experiment.tests` (id, label, measure, window_days, control_pct, segment_id) and
  `alpha`. Results always use these; changing them after seeing data is a new test.
- Readout null until `result_date` (last assignment + window) has passed and both arms have people. Range =
  difference ± z × pooled two-proportion standard error. Checks: `is_split_as_intended` (control share within
  `split_tolerance` of `control_pct`), `is_balanced` (both arms gave at the same rate in the 365 days before),
  `is_trustworthy` (both).
- z values come from a lookup in `pocore_helpers__z`; an α or power not in it fails the build.

## 8. Segments

- A segment is a true / false column at person × month-end, `is_<id>`.
- Standard (`std_`): engine columns on `pocore__snapshot__person_month_end`, one per lifecycle stage, starting from
  `is_standard_segment_population` (not deceased, individuals). Their KPI and window are on the stage list
  (`pocore_engine_config__lifecycle_stages`). Not editable per client.
- Custom (`cust_`): the client's `client_segments` model (reads the foundation views, one row per person ×
  month-end; every column besides the keys is `is_cust_<id>`), each column `is_segment_population and <rule>` (not
  deceased, organisations included). Every client has the model, even with no columns but the keys. In
  `client_segments.yml`, the column's description is the label and its `config.meta` may set `primary_kpi`
  (default `gave`) and `primary_window_days` (default `module__insights.window_days`).
- Rules use as-of columns and person columns only, never outcomes. Overlap is allowed.
- Ids are lowercase snake_case named for who is in them, with no version. A standard rule changes only in an engine
  release; to run two rules side by side, give the new one its own descriptive id.
- Test planning: `pocore__entity__segment` (`pocore_sql__segment_planning`, foundation view `foundation__entity__segment`),
  one row per segment: people now; the KPI pooled over the month-ends `pocore_sql__planning_periods` picks for the
  segment's window (finished ones: recent = last 3, typical = last 12, same season = 11–13 months before the latest;
  the same dates for every segment with that window), each weighted by its people; the planning rate (same season,
  else recent); worth of an extra success = successes' revenue ÷ successes − the rest's revenue ÷ the rest, over the
  recent month-ends; detectable lift = z · √(variance · (1/n_test + 1/n_holdout)), z for `alpha` (two-sided) plus
  `power`, n_holdout = `holdout_pct` of the people rounded up, null with no variance or an empty group; testable when the lift is at most `max_plausible_relative_lift` of the planning rate. The month-end table
  carries the same periods for the report window (`is_planning_now`, `_recent`, `_same_season`).
- Review a segment's size and mix with the client before planning or testing on it.
- The build's settings: `pocore__entity__build` (foundation view `foundation__entity__build`, saved query
  `build_settings`), one row: `as_of_date`, engine version, report window, `holdout_pct`, `test_z` and the other
  test-planning settings, so a report or a reviewer reads them from data.

## 9. Extending

A client never edits engine models or foundation views (`dbt deps` overwrites them; replacing one with
`+enabled: false` leaves the engine's guarantees). A new fact goes:

- Raw data about a person or gift: a column on the conform model.
- Worked out from engine tables for one client: a `client_<thing>` model at an engine grain (person; person ×
  month-end; gift): same key, tested unique, reads `foundation__*` only, its own semantic model on the same
  entity, as of the month-end only, never read by the engine. Don't repeat an engine dimension name.
- A count, sum, rate or filter: the client's metrics and saved queries.
- Needed by an engine calculation: a new optional input.
- Wanted by every client, or needing a person's earlier rows: standard engine logic, tested on the fixture.

## 10. Reconciliation and health

Both read the input as delivered (schema `pocore`).

- `pocore_admin__reconciliation`: every gift once, after `as_of` included, by fiscal year, month, category, person
  type, eligibility, exclusion reason, gift type, refund and `is_after_as_of`; `gifts` and `net_amount` add up
  across any grouping. No distinct counts.
- `pocore_admin__health`, one row per check, status ok / warn / info:
  - `data_freshness`: warn when the latest gift is more than 7 days before `as_of`.
  - `gifts_after_as_of`: info.
  - `months_without_gifts`: warn on any empty month in the lookback after the first gift.
  - `recurring_share_drop`: warn when the latest complete month's recurring share is under half the prior 12 months'.
  - `suspected_unlinked_recurring`: warn on eligible one-time gifts that look monthly (same macro as the warn test).
  - `possible_duplicate_gifts`: warn on extra eligible same-person, same-day, same-amount gifts.
  - `finance_match` per year: warn when engine net revenue (all gifts) differs from finance by more than
    `finance_tolerance_pct`; one info row when not supplied.
  - `eligible_share_12m`, `active_donors_12m`, `donors_total`, `gifts_total`: info.
- Phase 1 is done when `finance_match` is ok for the agreed years. Data-quality judgments belong in segment review.

## 11. Rules for the engine itself

- Idempotent: same inputs, same day, same outputs; any model rebuilds from scratch; no frozen state. History is
  recomputed, so late data can move past numbers; the archived HTML report is the record of what was said.
  Real-world events (launches, sends) come in as inputs, never as stateful models.
- Warehouses: BigQuery and DuckDB first-class; every change builds on BigQuery before release (DuckDB accepts SQL
  BigQuery rejects). Use dbt cross-database macros and the engine helpers (`pocore_helpers__clamp`, `__type_money`,
  `__string_literal`) instead of `least`/`greatest`, parameterized casts and doubled quotes.
- Versioning: clients pin an exact tag. MAJOR = an existing number, meaning or name changes (thresholds, bands,
  standard segments, bug fixes that move numbers, new required contract column). MINOR = additions only. PATCH = no
  output changes. The contract is versioned with the engine.

## 12. Out of scope and reserved

- Interval and bridge tables: reserved, none built (attribute history, dated household membership, soft credits).
- Future optional inputs: soft credits and tributes (never in revenue), gift allocations, pledges as commitments,
  recurring schedules with dated starts and cancels (schedule churn, upgrades), contactability.
- Running tests (assignment, lists), identity resolution, multi-currency, source-system conform templates.
