# po_core: spec

Status: **current as of 2026-12-15** (engine after 0.21.0, branch `docs-pass`). This is the contract and the rules;
version-by-version history is in `CHANGELOG.md` and `DESIGN_v0.2.0.md`, scope in `VISION.md`, every measure in
`MEASURES.md`, how the code fits together in `STUDY_GUIDE.md`. §7's decisions date from day one (2026-11-10) and are
kept with their reasoning; names in them are current.

---

## 1. Purpose and scope

`po_core` is a reusable dbt package. Each client project:

1. Builds its own **conform** models (raw → the contract shape, §6).
2. Points the engine at them with vars.
3. Gets tested facts about people and gifts (the `pocore__*` tables) without changing any engine code.
4. Copies the **reference project** (`integration_reference/`): the `foundation__*` views over those tables, the
   MetricFlow semantic models, metrics and saved queries, and the standard segments. The client owns the copy.

The engine ships SQL only. Numbers come out through MetricFlow over the client's foundation (§3): a report, a BI
tool or an agent runs a saved query, so an analyst can rerun it and read its SQL. The line between engine,
client and MetricFlow is §6.7.

**Method:** every contract column must be used by at least one fact or measure. If nothing uses a column, it doesn't
go in the contract.

---

## 2. Package interface

```yaml
# client dbt_project.yml
vars:
  po_core:
    people_model: conform_people   # default: people
    gifts_model:  conform_gifts    # default: gifts
```

- The engine owns `pocore_input__people` and `pocore_input__gifts`: views that select the contract columns from the
  client's model, with the contract enforced and tests attached. `pocore_client_config__input_model(input)` resolves
  `var('<input>_model')` to `ref(project_name, <model>)` (the root project), which makes the engine → client
  dependency explicit.
- Vars map model **names**, not paths. Client conform models can live in any folder.
- Engine models are tagged `pocore` (plus one tag per layer: `pocore_input`, `pocore_entity`, `pocore_event`,
  `pocore_rollup`, `pocore_finished`, `pocore_admin`, and per module), so `--select tag:pocore` works regardless of
  folder layout.
- When contract or tests fail, everything downstream in the engine is skipped (`dbt build`).
- **Rules are tests, not `constraints:`.** Constraints are ignored on views and informational-only on some warehouses.
- Every setting and its default: the engine's `dbt_project.yml` `vars: po_core:` block (foundation, modules,
  admin), and for modules `macros/client_config/pocore_client_config__module.sql`.

**Layers** (each reads only the ones above it):

| folder | schema | what |
|---|---|---|
| `1__input` | `pocore_internal` | the contract: views over the client's conform models, typed and tested |
| `2__base` | `pocore_internal` | one row per person; one row per gift, touch and activity, with the engine's definitions |
| `3__rollup` | `pocore_internal` | person × month-end, looking back (stage, totals) and ahead (outcomes) |
| `4__finished` | `pocore` | `pocore__entity__person`, `__gift`, `__date`, `__spend`, `__person__month_end`, `__person__acquisition` |
| `5__modules/<module>` | `pocore_internal`; `finished/` in `pocore` | movement, cohort, experiment |
| `9__admin` | `pocore` | `pocore_admin__reconciliation`, `pocore_admin__health` (§6.4) |

The client reads `pocore` through their own `foundation__*` views, never `pocore_internal` (visible, unsupported,
may change in any release).

### 2a. Client control and extension

**Where tables land:** the client's warehouse, through the client's dbt connection, in `<target schema>_pocore` and
`<target schema>_pocore_internal`. dbt always uses the **client's** `generate_schema_name`, so a client's schema
scheme applies to engine models too. Table name = model name.

**Clients control all of it** from their own `dbt_project.yml` (`models: po_core: ...`: `+schema`, `+alias`,
`+materialized`, `+database`, `+enabled`). Engine model files have no `config()` for schema, alias or
materialization, because in-file config would override the client's project.

**Extending the engine** (where a new fact goes: §6.7):

| Extension | How | Supported? |
|---|---|---|
| Own models on top | the client's models over their `foundation__*` views | Yes, the normal way |
| Own segments, cohort labels | client models at an engine grain (§6.7) | Yes |
| Own metrics and saved queries | their copy of the reference semantic YAML | Yes |
| Edit an engine model | Not possible: `dbt deps` overwrites package files | No |
| Replace an engine model | `+enabled: false` plus their own model | Discouraged: it leaves the engine's guarantees and may break on upgrade |
| Something generally useful | Contribute it to the engine (MINOR release) | Preferred |

---

## 3. Outputs

Numbers come out through **MetricFlow**: metrics and saved queries over the client's foundation views. There are
no summary tables. A report, a BI tool or the agent runs a saved query (or a metric query), and can name it, so an
analyst can rerun it, read its SQL (`mf query ... --explain`) or add it up from the foundation by hand.

**Foundation:** the engine's finished tables (schema `pocore`), each read by a one-line `foundation__*` view in the
client's project (copied from `integration_reference/`) with its semantic model; keys and `relationships` tested:

| engine table | grain |
|---|---|
| `pocore__entity__person` | person (with the client's own people columns, §6.5) |
| `pocore__cohort__person_acquisition` | new donor (cost per new donor, from spend; days from sign-up to first gift) |
| `pocore__event__touch` | touch (optional, `touches_model`): contract columns; labels on `pocore__event__activity`. Semantic model `touch`, dimensions only, joined on the shared `activity` key (`activity__campaign`) |
| `pocore__event__activity` | event of any type: the spine (gift; experiment assignment and one type per touch channel when those inputs are on). Shared columns, sequence labels and `previous_month_end_date` (the link to the month-end row before the event); detail per type joined on `source_id`. Semantic model `activity` (DESIGN_pre_1_0.md §2) |
| `pocore__event__gift` | gift (with the client's own gift columns) |
| `pocore__entity__date` | day (time spine, fiscal periods, `is_complete_month`) |
| `pocore__event__spend` | month × channel × vendor (no rows without `spend_model`) |
| `pocore__snapshot__person_month_end` | person × month-end: as-of facts (§5) and outcomes after it (§4) |
| `pocore__snapshot__person_fiscal_year` | person × fiscal year (movement status, own last year, same period) |
| `pocore__cohort__person_sustainer_month` | monthly donor × month since start |
| `pocore__cohort__person_donor_age` | new donor × age checkpoint (value to date, capped value) |
| `pocore__cohort__person_lead_age` | lead (signed up before giving) × months since sign-up (converted, observed) |
| `pocore__cohort__channel_payback` | channel × recruiting year (no rows without cost) |
| `pocore__cohort__person_experiment` | person × test (experiment module) |
| `pocore__entity__experiment` | test: the readout (experiment module) |

**Saved queries** (`integration_reference/_foundation__saved_queries.yml`, and `experiment_results` in
`foundation__entity__experiment.yml`): `giving_by_month(_and_channel)`,
`donor_file_by_year(_and_channel)`, `donor_movement_by_year`, `monthly_donor_retention(_by_year,
_by_year_and_channel)`, `new_donor_value_by_age(_and_channel)`, `new_donor_value_by_channel_all_years`, `time_to_first_gift_by_year`,
`lead_conversion_by_age`, `one_time_donors_by_cohort_year`,
`lifecycle_by_month_end`, `people_by_signup_month`, `acquisition_spend_by_month`, `channel_payback`, `contact_response_by_month`,
`experiment_results`. Values worked out per segment, test or channel (is testable, the readout, the payback month) are
dimensions of that entity, never metrics: shown or grouped by, not added up.

**Segments** are true / false columns, not tables: the standard ones (`is_std_*`) on `pocore__snapshot__person_month_end`, a
client's own in their `client_segments` model, and one saved query each, `segment_<id>` (§5a, §6.7).

**Admin** (schema `pocore`): `pocore_admin__reconciliation` (sign-off totals, every gift once) and
`pocore_admin__health` (§6.4).

**The report** (insights module) reads no engine tables of its own: its settings, wording and checkboxes come from
the macro `pocore_report__settings` (through dbt), its numbers from the saved queries and MetricFlow.

Tests: engine logic is checked by dbt tests on the fixture; the saved queries' results by
`integration_tests/scripts/check_saved_queries.py` against hand-worked values
(`integration_tests/saved_query_expectations.yml`), run after `dbt build`.

### 3.1 Test planning (pocore-insights `planning.py`, from the `segment_<id>` saved queries)

One MetricFlow query for all segments: the month-end metrics (people, finished people and revenue in each window) by
month-end, grouped by every segment column and KPI flag; each segment adds up the rows where its column is true (one
grouped query costs about what one segment did). The rest is plain Python. A month-end whose window hasn't
finished is never pooled. Three rates, each pooled over finished month-ends (Σ successes ÷ Σ people):

| rate | month-ends | use |
|---|---|---|
| `rate_typical` | the last `baseline_typical_months` (12) | context: the 12-month average |
| `rate_recent` | the last `baseline_recent_anchors` (3) | context: has something changed lately? |
| `rate_same_season` | 11–13 months before the latest month-end | **planning**: a test launched now runs through the same season. Year-end giving makes "recent" wrong every autumn. |

The planning rate = same season, else recent (`planning_basis` says which). Known limit: after an unusual year (e.g. a
surge), last year's season overstates this one. `is_unstable`: recent differs from typical by more than
`baseline_instability_threshold` (0.25), or the typical month-ends vary more than 2×.

Detectable lift = (z₁₋α/₂ + z_power) · √(variance · (1/n_test + 1/n_holdout)), with `holdout_pct` of the segment's
people now held back. `is_testable` = detectable lift ÷ planning rate ≤ `max_plausible_relative_lift` (0.5).

**What a test aims to move** (the saved query's `config.meta`): `primary_kpi` (gave, retained, started_monthly or
revenue_per_donor) within `primary_window_days`. **Value** (observational, rough sizing, not a forecast):
`value_per_point` = people × 1 point × the revenue gap (revenue among people who succeeded minus among those who
didn't, recent month-ends): what each +1 point on the measure is worth; the headline for ranking segments.

**Statistical settings are levers, but they get locked.**

| setting | default |
|---|---|
| `module__experiment.alpha` (two-sided; also the readout's confidence range) | 0.05 |
| `module__insights.power` | 0.8 |
| `module__insights.holdout_pct` | 15 |
| `module__insights.baseline_typical_months`, `baseline_recent_anchors` | 12, 3 |

- These are planning settings. The values a client actually tests with are recorded in `module__experiment.tests` before launch (pre-registration, §10).
- Results always use the pre-registered values. Changing them after seeing data means a new experiment, never a re-read.

Day-one deliverable phrased for the client: *"A 15% holdout on lapsed donors detects a 3-point reactivation lift, readable by May."*

### 3.2 Sustainer LTV (`pocore__cohort__person_sustainer_month` → saved query `monthly_donor_retention_by_year`)

- Month 1 = month of the donor's first recurring payment (donor-level: restarts keep the original start). Revenue = recurring payments only.
- Survival at month N and LTV through month N divide by sustainers who have **reached** month N; null until someone has. Never extrapolated. (The demo's spreadsheet method divides by all starters; the two agree exactly for cohorts that have all reached N.)
- Cost: cost per new donor and payback by channel are `pocore__cohort__person_acquisition` and `pocore__cohort__channel_payback`. The sustainer CPA and LTV:CPA columns went with the cohort summary tables in step 4 (no report used them); a metric on the foundation when someone asks.
- Settings: `module__cohort.survival_months` [2, 6, 12, 24], `module__cohort.ltv_horizons_months` [12, 24, 60].
- Attribution modelling (how cost is allocated) stays in the client's conform, not the engine.

---

## 4. KPIs (outcomes after each month-end)

**General form:** for people in segment S at month-end A, the outcome happens in `(A, A + N days]`. The denominator
is everyone in S at A. Experiments use the same definition with A = the test's `assigned_date`, so the baseline you
planned with and the result you report mean the same thing.

**The KPI rule:** every experiment KPI has **one person per denominator unit** and is either a **rate** or a
**capped mean**. Anything else (average gift size, medians, survival curves) is **descriptive only**: fine in a
report, never in power or results.

**The window is part of the column name, fixed by the engine:** 30 / 90 / 180 / 365 days (`retained`: 90 / 180 /
365), so every client gets the same columns on `pocore__snapshot__person_month_end`: `gave_<N>d`, `started_monthly_<N>d`,
`retained_<N>d`, `revenue_<N>d` (capped), `revenue_uncapped_<N>d`, `is_complete_<N>d`. Long-run columns at 730 and
1095 days (`gave`, `revenue_uncapped`, `is_complete`) are descriptive only, and so is the next gift as survival data:
`next_gave_date` / `days_to_next_gift` (the first qualifying gift within 1095 days) with `days_observed` (days to
`as_of`, at most 1095), so a null reads "no gift in `days_observed` days", never "never gave". Only the window agreed
before launch counts as a test result. Every looking-ahead column is a target: in a prediction model, features come
from the looking-back columns only.

| kpi | type | typical segment / framing |
|---|---|---|
| `gave` | rate | new donors ("second gift"), lapsed ("reactivation"), active one-time ("retention") |
| `started_monthly` | rate | one-time donors and prospects ("converted to monthly giving"): the first payment of a new recurring schedule |
| `retained` | rate | sustainers ("still giving monthly N days later"): a recurring payment in the `recurring_active_days` (45) up to day A + N, the same rule as the sustainer stage |
| `revenue_per_donor` | mean (capped) | any: `revenue_<N>d` |

An incomplete window (`is_complete_<N>d = false`) is partial and never pooled or reported as final.

**Qualifying gift** (counts for `gave`): a non-refund gift with `is_kpi_eligible = true` where either
- `gift_type = 'one_time'`, or
- it is the first payment of a `recurring_schedule_id` not seen before A (a new sustainer sign-up).

Routine recurring payments don't count. **Upgrades to an existing schedule don't count on day one.** They become their own KPI once `recurring_schedules` is available.

**Revenue cap:** `revenue_<N>d` is each person's net revenue in the window, floored at 0 and capped at `var('revenue_cap')` (default $1,000; revisit per client, e.g. 99th percentile). `revenue_uncapped_<N>d` is reported descriptively, so finance totals stay recognisable. The spec and the client deliverables must say clearly that experiment revenue is capped.

**Deferred:**
- Schedule-level recurring churn (needs `recurring_schedules`). Person-level retention is covered by `retained`.
- Upgrades (needs `recurring_schedules`).
- Unsubscribe guardrail (needs `contactability_events`).

---

## 5. As-of facts: `pocore__snapshot__person_month_end`

**Grain:** `person_id × month_end_date`. Every as-of value uses only gifts with `gift_date <= month_end_date`
**and `is_kpi_eligible = true`**. A person appears from the first month-end on or after their `created_at`. The outcome
columns on the same row (§4) look forward and are never used in segment rules.

**Month-ends:** the last `snapshot_lookback_months` (default **72**, i.e. 6 years) up to as_of. Not daily.
(Experiment readouts anchor on the client's `assigned_date`, §10.)
- **This limits month-end rows, not history.** Lifetime values and first gift dates use all past gifts.
- **Size:** about people × 72 rows; 200k people is ~14M rows, fine as a full rebuild on BigQuery or Snowflake.
- **Built design (simple on purpose):** each person × month-end joins that person's gifts dated on or before it,
  aggregated with plain conditional sums (`pocore_rollup__person__month_end_lookback`). About 5s / 3.1M rows on
  BigQuery for 77k people. Optimization path for large clients (around 1M people), in order; none changes outputs
  (PATCH releases):
  1. partition / cluster by `month_end_date`;
  2. incremental (new month-ends plus a reprocessed trailing window, e.g. 3 months, because late gifts change
     recent month-ends), required to match `--full-refresh` exactly (tested), or it breaks D9;
  3. shorter `snapshot_lookback_months`;
  4. a windowed running-total design.

The list of as-of columns is `macros/columns/pocore_columns__person_month_end.sql`; the main ones:

| feature | derived from | notes |
|---|---|---|
| `first_gift_date`, `first_gift_amount`, `first_gift_band` | gifts | engine bands (v0.19.0): `Under $25`, `$25 - $99`, `$100 - $249`, `$250 - $999`, `$1,000+`, `No gift yet` |
| `lifetime_giving_band` | gifts | engine bands (v0.19.0): `$0`, `$1 - $99`, `$100 - $249`, `$250 - $999`, `$1,000+` |
| `last_gift_date`, `days_since_last_gift` | gifts | |
| `gift_count_12m`, `net_giving_12m`, `largest_gift_12m` | gifts | refunds netted, dated by refund date |
| `gift_count_lifetime`, `net_giving_lifetime`, `largest_gift_lifetime` | gifts | |
| `is_new_donor` | gifts | first gift ≤ 90 days ago. A flag, so it can combine with other stages (e.g. new monthly donors = `is_new_donor and is_recurring_active`). |
| `is_reactivated` | gifts | gave in the last 365 days, after a gap of more than 365 days before that |
| `first_gift_year`, `last_gift_year` | gifts | calendar year |
| `net_giving_ytd` | gifts | net eligible giving, Jan 1 to the month-end (calendar year, not fiscal) |
| `net_giving_prior_year` | gifts | net eligible giving in the full previous calendar year |
| `gave_prior_year_not_ytd` | gifts | calendar-year LYBUNT. Depends on time of year: in February almost everyone qualifies, so it's most meaningful from about Q3 (say so in the column description). |
| `is_recurring_active` | gifts | a recurring payment within the last `recurring_active_days` (default 45). Its job is to keep sustainers out of the other stages. A future `recurring_schedules` input (§6.3) would replace the heuristic with dated schedules: same column, more accurate. |
| `lifecycle_stage` | the above + `people.created_at` | exactly one of `sustainer` / `new` / `active` / `lapsed` / `deep_lapsed` / `prospect`; fixed rules (see D6) |
| `previous_lifecycle_stage`, `stage_entered_month_end`, `months_since_stage_entered`, `stage_tenure_band`, `is_stage_entered_before_data` | the person's own earlier month-ends | how long in the current stage: the stage at the previous month-end (null at the first), the first month-end of the current unbroken run, months since (0 = entered at this month-end), engine band, and whether the run starts at the first month-end the engine looks at for someone who existed before it (start unknown, months a minimum). Who entered a stage: `lifecycle_stage = X and months_since_stage_entered = 0` (`previous_lifecycle_stage <> X` misses people at their first month-end). |
| `acquisition_channel`, `acquisition_theme`, `region` | people | current value, allowed under D7; on `pocore__entity__person`, reached through the person entity |

Not built: reachable channels (needs `contactability_events`).

These columns (plus person columns) are the **menu for segment rules**; each has a description in
`models/4__finished/_pocore_finished.yml`.

---

## 5a. Segments

A segment is a true / false column at person × month-end, `is_<id>`, and a saved query `segment_<id>` whose `where`
is that column (how and why: §6.7).

| | Defined in | Changed by | Id prefix |
|---|---|---|---|
| **Standard** | columns on `pocore__snapshot__person_month_end`, saved queries in `_foundation__segments.yml` (copied whole) | engine release only | `std_` |
| **Custom** | the client's `client_segments` model + their own `segment_cust_*` saved queries | you and the client, per client | `cust_` |

- Every column is `is_segment_population and <rule>`; `is_segment_population` (on `pocore__entity__person`) is everyone who
  isn't deceased, organisations included. Standard segments start from `is_standard_segment_population` (its individuals: they are
  individual-donor playbooks, decided 2026-12-16), and so does the report's group builder. A custom segment can
  include organisations. The rule uses facts as of the month-end only (never the outcome columns).
- Standard segments can't be edited per client. "Lapsed, but our way" becomes a custom segment
  (`cust_lapsed_clientx`), so standard segments stay comparable across clients.
- **Naming:** lowercase snake_case, `std_` / `cust_` prefix, named for who is in it. **Changing a rule:** a standard rule
  changes only in an engine release (CHANGELOG entry; clients pinned to the old version keep the old rule, and history
  is recomputed under the new one). To run two rules side by side, give the new one its own descriptive id
  (`cust_lapsed_18m` next to `std_lapsed`), not a version number. **Overlap is allowed.**
- The saved query's `config.meta`: `primary_kpi`, `primary_window_days`, and optionally `boxes` (the report
  checkboxes that make up the segment exactly, for "Start from"; pocore-insights stops if they select different people).
- How long someone has been in a segment: for lifecycle segments, the stage tenure columns on the month-end table
  (§5). Arbitrary segments have no tenure (the segment module's terms table retired with it).
- **Sign-off:** before a segment is used for planning or an experiment, review its size and mix with the client
  (`mf query --saved-query segment_<id>`, grouped by any dimension).
- **Engine version pinning:** a rule's text can stay the same while its meaning changes if an engine release changes
  how a column is computed. Clients pin an engine version; any change to a column's calculation is a breaking release;
  experiments record the engine version they launched on.

---

## 6. Canonical contract (v0)

### 6.0 Conform requirements (decided 2026-12-04)

Conform is where each client's meaning is settled; the engine does the same maths for everyone on whatever it
receives. Four rules every conform project must meet:

1. **One kind of person per client.** The contract's `person_id` is the unit everything is counted in: retention,
   cohorts, segments, tests. Conform chooses it once per client: individuals (hard credit), or households
   (`person_id` = household id), or individuals with some gifts reassigned (e.g. a donor-advised fund or matching
   gift credited to the advisor or employee). A gift belongs to exactly one person.
2. **Both views = two runs, never one mixed table.** A client who wants individual and household views gets the
   engine run twice on two conform outputs, each in its own schemas. Not built yet: needs a setting that names the
   unit and goes into the schema names; build it when a client asks.
3. **Mixed soft credits are out of scope** (custom analysis on the foundation tables). Counting a soft credit toward
   someone's retention without double-counting the dollars needs gifts linked to several people, with separate
   credit and money totals. If it is ever needed by every client, the seam is ready (rule 4).
4. **Stable person ids, with a merge map.** `person_id` must not change between runs. Conform resolves duplicates and
   applies the CRM's merge history (old id -> surviving id) to EVERY input that carries a person id: people, gifts,
   test assignments, anything added later. Test lists are the trap: they are recorded with the id at the time of
   the test, so an unmapped merge silently drops that person from the test.

**The seam that keeps rule 3 possible:** person-level logic reads gifts only through the event layer
(`pocore_base__gift`), never from the input or foundation gift tables directly. "Money" (revenue, the waterfall,
finance sign-off) and "credit" (who gave: retention, cohorts, segments) are separate ideas even though today they are
the same column. Soft credits, if ever added, enter there as credit-only rows, and money totals keep counting hard
credits only.

### 6.1 `people`

| column | type | required | tests | used by |
|---|---|---|---|---|
| `person_id` | string | yes | not_null, unique | everything |
| `created_at` | date | yes | not_null | when a prospect exists; `prospect` stage |
| `person_type` | string | yes | accepted: `individual`, `organization` | reconciliation breakdown; acquisition (individuals) |
| `household_id` | string | optional column | blank or missing -> `person_id` | household counts (today's membership; household-level stage = a second run, §6.0 rule 2) |
| `is_deceased` | boolean | yes | not_null | segment population (never in a treatment list) |
| `region` | string | nullable | | person dimension |
| `acquisition_channel` | string | nullable | | person dimension; spend and payback join on it |
| `acquisition_theme` | string | nullable | | person dimension |
| `source_system`, `source_record_id` | string | nullable | not_null (warn) | lineage: trace any row back to the source |

`people` includes contacts with zero gifts (prospects). `created_at` is required so that a prospect never appears at
month-ends before they existed. Any other column is the client's own (§6.5).

**Do not add** to `people` any client field that changes *because of* giving, such as donor status, major-donor flag
or lifecycle stage (see D7). The engine derives those from `gifts`.

### 6.2 `gifts`

| column | type | required | constraints / tests | used by |
|---|---|---|---|---|
| `gift_id` | string | yes | not_null, unique | tests |
| `person_id` | string | yes | not_null, relationships → `people` | everything |
| `gift_date` | date | yes | not_null; client-local date (D5). Gifts after as_of are kept in reconciliation, not used; stale data shows in health (§6.4) | as-of facts, KPIs |
| `amount` | numeric | yes | not_null; refunds negative, others positive | giving features |
| `gift_type` | string | yes | accepted: `one_time`, `recurring` | qualifying-gift rule, `is_recurring_active` |
| `recurring_schedule_id` | string | conditional | not_null when `gift_type = 'recurring'` | qualifying-gift rule |
| `is_refund` | boolean | yes | `is_refund ⇒ amount < 0` | netting |
| `gift_category` | string | yes | accepted: `cash`, `pledge_payment`, `matching`, `daf`, `grant`, `bequest`, `in_kind`, `other` | default eligibility rule; reconciliation; cross-client benchmarks |
| `is_kpi_eligible` | boolean | yes | not_null | as-of facts and KPIs use only eligible gifts |
| `exclusion_reason` | string | conditional | null ⇔ `is_kpi_eligible`; free text, e.g. `capital_campaign`, `event_fmv` | reconciliation breakdown |
| `source_system`, `source_record_id` | string | nullable | not_null (warn) | lineage |

**Conform labels; it never drops revenue.**
- Every hard-credit revenue row goes into `gifts`.
- Soft credits are the one exception: they aren't revenue rows, and including them would double-count.
- Client-specific rules ("exclude the capital campaign", "event tickets above fair market value only") set `is_kpi_eligible = false` with an `exclusion_reason`. They never delete the row.

The suggested default is that `cash`, `pledge_payment` and `daf` count. Conform writes both columns as plain SQL, the
default plus the client's own rules, and keeps them in agreement:

```sql
gift_category in ('cash', 'pledge_payment', 'daf')
    and coalesce(campaign_code, '') != 'CAPITAL-2026'          as is_kpi_eligible,   -- client rule
case
    when gift_category not in ('cash', 'pledge_payment', 'daf') then 'category_' || gift_category
    when campaign_code = 'CAPITAL-2026'                         then 'capital_campaign'
end                                                             as exclusion_reason
```

`is_kpi_eligible` is client-specific by design. Cross-client benchmarks recompute eligibility from `gift_category` with the suggested default and ignore the flag.

**Unlinked recurring payments (known gap, partly covered).** If a recurring payment arrives without its `recurring_schedule_id`, conform may label it `one_time`. No contract rule is broken, but the routine payment then counts as "gave again" and inflates the `gave` KPI. Three layers of defence:

1. **Conform guidance:** derive `gift_type` from the most reliable signal the CRM has (in NPSP, the recurring-donation lookup *and* the payment or record type), not from schedule-id presence alone. Where two signals exist, add a client-side test comparing them.
2. **Engine test `pocore_suspected_unlinked_recurring` (severity `warn`).** It flags non-refund `one_time` gifts that look recurring:
   - **Partial pattern:** same person and amount as one of that person's recurring gifts, 25–35 days apart.
   - **Full pattern:** 3+ `one_time` gifts of the identical amount at 25–35 day intervals.

   It's `warn` because some genuine donors give the same one-time amount monthly. The warning prompts a review; it doesn't block.
3. **Reconciliation:** recurring share by month (§6.4). A sudden drop signals that schedule linking broke in the CRM.

Not caught: unlinked payments with irregular amounts, or non-monthly (quarterly/annual) schedules. Accepted.

### 6.3 Optional inputs

Built: `spend_model` (acquisition spend: cost per new donor and payback), `experiment_assignments_model` (§10) and
`touches_model` (every contact with a person, channels from a fixed list; on the event spine, `pocore__event__activity`);
columns in `models/1__input/_pocore_input.yml`. Proposed, not built: the two below.

Optional inputs never change required columns or outputs. When one is present, a feature gets more accurate or a KPI becomes available.

**`recurring_schedules`** (enabled with `recurring_schedules_model`)

| column | type | required | constraints / tests |
|---|---|---|---|
| `recurring_schedule_id` | string | yes | not_null, unique; every `gifts.recurring_schedule_id` must match one |
| `person_id` | string | yes | relationships → `people` |
| `start_date` | date | yes | not_null |
| `cancel_date` | date | nullable | null = still active; `>= start_date` |
| `amount`, `frequency` | numeric, string | yes | for later upgrade and churn KPIs |

A table with only a current status (no dates) **does not qualify**. Applying today's status to past snapshots leaks the future (D7), which is worse than the heuristic.

**`person_attribute_history`** (future): slowly changing dimension (SCD Type 2) history (`person_id`, `attribute`, `value`, `valid_from`, `valid_to`). When present, attributes like `region` use the value that was valid at each month-end. When absent, the current value is used.

### 6.4 Reconciliation and project health (engine-provided, human sign-off)

Two tables in schema `pocore` (client and consultant both read them):

- **`pocore_admin__reconciliation`**: one row per month × `gift_category` × `person_type` × eligibility / `exclusion_reason` × `gift_type` × refund × `is_after_as_of`; `gifts` and `net_amount`. Every gift in the input counted once, nothing dropped. Additive, so any grouping is correct: "$4.2M = $3.9M eligible + $180K capital campaign + $120K event fair market value", or recurring share by month. No distinct-person counts (not additive).
- **`pocore_admin__health`**: one row per check (`finance_match`: one per year), `value` vs `threshold`, `status` ok / warn / info, plus run context (`as_of`, fiscal year start, modules on). Covers what is *allowed but needs a human*; the dbt tests already stop the build on broken data and aren't repeated.

| check | warns when |
|---|---|
| `data_freshness` | latest gift > 7 days before `as_of` (a stalled source sync) |
| `gifts_after_as_of` | info: count (in reconciliation, not in the engine) |
| `months_without_gifts` | any month in the lookback, from the first gift on, has no gifts |
| `recurring_share_drop` | latest complete month's recurring share < half the prior 12 months' |
| `suspected_unlinked_recurring` | any (same logic as the warn test, shared macro) |
| `eligible_share_12m`, `active_donors_12m`, `donors_total`, `gifts_total` | info |
| `finance_match` (per year) | engine net revenue (all gifts) differs from finance by more than `finance_tolerance_pct` (default 1) |

**Finance totals (optional input):** the client points `finance_totals_model` at a model or seed with `(giving_year, finance_revenue)`, the finance-reported (usually audited) revenue. Not set: one `finance_match` row says "not supplied". **Phase 1 is finished when `finance_match` is ok for the agreed years**, not when the tests pass; when it warns, `pocore_admin__reconciliation` shows where the gap is.

Thresholds are fixed numbers until a client needs different ones. The check list grows only when a real conform surprises us. Data-quality judgments (are the regions right?) belong in the segment sign-off (§5a), not here. A segment with nobody in it: pocore-insights warns when it builds the report.

### 6.5 The client's own columns

Any column of the client's conform people or gifts model that isn't a contract column is the client's own. Nothing to
configure, no `attr_` prefix:

- **Copied onto the finished tables:** the engine copies every client column, unchanged, onto `pocore__entity__person` /
  `pocore__event__gift`, so the client's `foundation__entity__person` / `foundation__event__gift` views carry it, and nowhere else. The
  engine reads the column list from the warehouse when it runs. A client column with an engine column's name stops
  the build (a segment rule naming it would be ambiguous).
- **Segment columns** (`client_segments`) and **`module__insights.dimensions`** name client person columns directly
  (`is_board_member`).
- **Bands** on client data are a `case` in the conform model, a column like any other. The engine bands only what it
  works out (`first_gift_band`, `lifetime_giving_band`, `stage_tenure_band`). The report lists a client column's
  values alphabetically.
- **MetricFlow:** a `dimension:` line in the client's copy of the reference `foundation__entity__person` or `foundation__event__gift` YAML makes the
  column a dimension (`person__<column>`, `gift__<column>`). The semantic layer is the client's copy of the
  reference project's files, not part of the package; see `DESIGN_foundation_semantic.md`, "Revision 2026-12-14".
- **No per-person cost** (removed in 0.24.0): cost per new donor is always the channel's fiscal-year spend ÷ its new
  donors (`pocore__cohort__person_acquisition`). Clients rarely know cost per person, and mixing the two over-allocated spend.
  A vendor paid per sign-up is loaded as spend. An `acquisition_cost` column on the people model is now just a client
  column.
- **D7 applies:** current values only, so person columns must not change *because of* giving (fine: board member,
  volunteer, screened wealth rating; never: donor status, major-donor flags).
- Removed: `people_extra_columns`, `gifts_extra_columns`, `acquisition_channel_bands` (0.20; since 0.21.1 setting
  one is ignored). A removed setting stops the build with what to do for one release, then is simply ignored.

### 6.6 Tiers: what a client must supply, and what's optional

| tier | what's missing | engine behaviour |
|---|---|---|
| Required contract | `people` or `gifts` can't be produced | No engine. Closing this gap *is* the conform work. |
| Optional column | e.g. `region`, `acquisition_theme` (nullable contract columns) | Everything runs; that dimension is empty. |
| Optional module | a whole area is absent or untrustworthy | Switch the module off; its models aren't built, so its tables don't exist (better than empty tables a BI tool or LLM reads as zeros). |

Client switch: `vars: {po_core: {module__insights: {enabled: false}}}` (the rest of the block can stay). Engine models
opt in with `{{ config(enabled=pocore_client_config__module_enabled('<module>')) }}`.

| module | models | needs | switch |
|---|---|---|---|
| core | input, entity, event, rollups, `4__finished`, admin | people + gifts | always on |
| `movement` | `pocore__snapshot__person_fiscal_year` | people + gifts | always on |
| `cohort` | `pocore__cohort__person_sustainer_month`, `__donor_age`, `__lead_age`, `pocore__cohort__channel_payback` | people + gifts (spend optional) | always on (`sustainer_month` has no rows without monthly donors, `payback` none without cost) |
| `experiment` | `pocore__cohort__person_experiment`, `pocore__entity__experiment` | `experiment_assignments_model` (§10) | off without the input |
| `insights` | no tables: the report's settings (`pocore_report__settings`) | | on |

- **Engine rule:** nothing outside a module may `ref()` a model inside it (dbt fails at parse time when the module is off).
- A setting a module doesn't have (a typo) stops the build and lists the real ones.
- **Switching a module off later doesn't drop its old tables:** dbt never drops models it no longer builds. Drop them by hand (or in the client's deploy script).

### 6.7 Extending po_core: where a new fact goes (2026-12-14)

The line: **the engine (and dbt) works out facts about each row that need history; MetricFlow counts and sums rows.**
MetricFlow filters, groups, joins on keys and does calendar windows; it can't work out a person's stage last month, a
run of months, a window that starts at the person's own first gift, or a percentile then a cap. A client never edits
engine models or the `foundation__*` views. A new fact goes in one of these places:

| the fact is ... | where it goes | example | engine release? |
|---|---|---|---|
| raw data about a person or gift, from a source system | a column on the conform people / gifts model (§6.5), copied onto `pocore__entity__person` / `pocore__event__gift` | board member, campaign code | no |
| worked out from the engine's tables, for one client | **a client model at an engine grain** (below) | a custom segment, a custom cohort label, "gave to the emergency appeal in the last 12 months" | no |
| a count, sum, rate or filter | metrics and saved queries in the client's semantic YAML | lead conversion by channel | no |
| needed by an engine calculation | an engine input (a client model named in a var: `spend_model`, `experiment_assignments_model`) | recruitment spend | one per new kind of input |
| wanted by every client | standard engine logic, tested on the fixture | time to first gift | yes |

**A client model at an engine grain** is the client's own dbt model with exactly one row per row of an engine table
(person; person x month-end; gift), the same key columns, and its own small semantic model on the same entity, so
MetricFlow joins it one-to-one and every metric that reaches that entity can filter or group by its columns:

1. **Grain and key:** one row per engine row, same key (`person_id`; `person_id` + `month_end_date`; `gift_id`).
   Test it unique (`po_core.pocore_unique_combination`).
2. **Read the `foundation__*` views** (and the client's other models), never `pocore__*` or conform directly.
3. **Semantic model:** primary entity = the engine table's entity (`person`; `person_month` with the same `expr`:
   `concat(person_id, '|', cast(month_end_date as string))`). Don't repeat a dimension name the engine's YAML already
   has for that entity, and don't make `month_end_date` a dimension (dbt Core rejects both).
4. **As of the month-end** (person x month-end grain): only facts dated on or before the month-end. Never the outcome
   columns (`gave_<N>d`, `revenue_<N>d`, `started_monthly_<N>d`, `retained_<N>d`, `is_complete_<N>d`): they happen
   after the month-end.
5. **Downstream only:** the engine never reads it. If an engine calculation needs the fact, it's an input or standard
   logic instead.
6. Person x month-end models are big: materialize them as tables.

Names: `client_<thing>` is the client's own model at an engine grain.

**Segments** are true / false columns at person x month-end: the standard ones (`is_std_*`) on
`pocore__snapshot__person_month_end`, the client's in `client_segments`, each `is_segment_population and <rule>`
(`is_segment_population`, on `pocore__entity__person`: everyone who isn't deceased, organisations included). `client_segments` reads
`foundation__snapshot__person_month_end` and `foundation__entity__person`, one row per person x month-end. The report finds them through saved queries named `segment_<id>` (`_foundation__segments.yml`, and the
client's own) whose `where` is just the column, with `config.meta` `primary_kpi` / `primary_window_days`.

**Cohort labels** are columns at person grain (`client_people`): e.g. `first_gift_campaign`. Every cohort table reaches
the person entity, so `new_donor_value_by_age`, monthly-donor retention, lead conversion ... can all be grouped by
`person__first_gift_campaign` with no engine change. What the cohort tables themselves work out (value N months after
the person's own first gift, survival in month N, the 95% cap, payback month) stays in the engine: those need a
window that starts at each person's own date, which MetricFlow can't do.

**Stage tenure** is the worked example of a fact that needs history and every client wants, so it's standard engine
logic: `pocore__snapshot__person_month_end` carries `previous_lifecycle_stage`, `months_since_stage_entered`,
`stage_tenure_band` and `is_stage_entered_before_data` (§5). With them MetricFlow answers "who entered lapsed each
month, and from where" and "how long have people been lapsed" with plain filters, and a segment like "lapsed less than
6 months" is one more `client_segments` column (`lifecycle_stage = 'lapsed' and months_since_stage_entered < 6`). The
same applies to anything derived from the engine's columns: if the client can write it from one month-end row (plus
person columns) it's a client column; if it needs the person's earlier rows it's engine logic.

Tested (integration_tests): standard and `client_segments` membership and baselines are hand-worked
(`assert_segment_membership_2026_09_30`, `assert_segment_baselines`); pocore-insights checks its planning numbers on
the same project; `client_people.first_gift_campaign`
groups new-donor value by first-gift campaign (hand-worked); stage tenure is hand-worked for D01 / D09 / D10
(`assert_stage_tenure`).

---

## 7. Decisions

- **D1 Gift definition: conform labels, the engine uses the labels.**
  - `gifts` contains all hard-credit revenue, each row labelled with a `gift_category`. Pledges themselves are not gifts; their payments are (`pledge_payment`).
  - Soft credits are excluded entirely.
  - Matching gifts stay with the matching organization, not the employee.
  - DAF gifts are attributed to the recommending individual, not the fund.
  - Default KPI eligibility: `cash`, `pledge_payment`, `daf`. Client exceptions go through `is_kpi_eligible` / `exclusion_reason` (see §6.2).
- **D2 Person identity:** `person_id` = the unit you communicate with, so that randomization never splits a household across arms (contamination).
  - Default is the **household** for clients that use direct mail; contacts are acceptable for email-only programs.
  - One grain per client, chosen in conform, documented, and not changed.
  - The engine doesn't know which grain it is.
- **D3 Time:** `as_of` = data through = **yesterday**, the build day minus one; clients set nothing. Nothing dated after it enters the engine; report periods are query filters, and past month-ends stay in the month-end tables, so there is no re-running as of an old date. Var `as_of` overrides it only so the integration tests can freeze "today" on fixed seeds. (Was: a required var, 2026-12-11.)
- **D4 Refunds:** separate rows with negative amount, dated at the refund date, with `is_refund = true`. Accepted consequence: a gift inside a KPI window that is refunded after the window still counts as "gave."
- **D5 Currency and timezone:**
  - A single reporting currency; multi-currency is out of scope.
  - `gift_date` is the client's **local** date. Conform converts timestamps before truncating, so a gift at 11pm Pacific on Dec 31 stays in the right fiscal year and year-end campaign.
- **D6 Lifecycle thresholds: fixed in the engine, not overridable per client.** Standard segments are built on `lifecycle_stage`, so they must mean the same thing everywhere. A client who wants different thresholds writes a custom segment on the as-of columns (e.g. `days_since_last_gift between 548 and 1095`).
  - **Exactly one stage per person per month-end.** Rules are checked in this order, and the first match wins. Gifts used: eligible, positive (non-refund), on or before the month-end.

    | order | stage | rule (days = month-end − date) |
    |---|---|---|
    | 1 | `sustainer` | `is_recurring_active` |
    | 2 | `new` | first gift ≤ 90 days ago |
    | 3 | `active` | last gift ≤ 365 days ago |
    | 4 | `lapsed` | last gift 366–730 days ago |
    | 5 | `deep_lapsed` | last gift > 730 days ago |
    | 6 | `prospect` | created on or before the month-end, no gifts |

  - **Days, not months:** exact and the same on every warehouse. Month, year and fiscal-year columns are derived from the stored dates (`pocore_helpers__fiscal_year` for fiscal years).
  - **Combinations use flags, not stages:** `is_new_donor`, `is_recurring_active`, `is_reactivated` (§5).
  - **Refunds and recency (option a):** recency ignores refunds, so a person whose only gift was refunded stays `new`/`active`. Upgrade path: an optional `original_gift_id` on refund rows.
  - **Exact edges:** 365 days = `active`, 366 = `lapsed`; 730 = `lapsed`, 731 = `deep_lapsed`. Tests check these dates.
  - **Changing thresholds is a breaking (major) engine release.** Adding columns or flags is not.
  - **How long in the stage** is engine logic (it needs earlier month-ends): the stage tenure columns, §5.
- **D7 Current-value attributes:**
  - Allowed without history when they change rarely and not because of giving (region, acquisition channel or theme). The small leakage is documented.
  - Never accepted when they change *because of* giving (status, major-donor flags, client lifecycle fields).
  - Upgrade path: the optional `person_attribute_history` input (§6.3). This is non-breaking.
  - Recommended for every client from day one: a dbt snapshot of the people conform model. History can only be collected going forward, so it's cheap insurance even before the engine uses it.
- **D8 Segment definitions** (revised 2026-12-14; was: rules as YAML vars read by an engine module): a segment is a true / false SQL column in the client's project and a `segment_<id>` saved query (§5a, §6.7). Versioned in git, tested like any model, and every number about it goes through MetricFlow. The engine has no segment settings.
- **D9 The engine is always idempotent.** Same inputs on the same day give the same outputs (finished windows don't change from day to day), and any model can be fully rebuilt at any time. Real-world events (experiment launches, sends) come in as **inputs**, never as stateful models.
- **D10 Warehouses:**
  - **BigQuery** (demo/dev) and **DuckDB/MotherDuck** are first-class from day one. `integration_tests/` run on local DuckDB: fast, free, no credentials, and it keeps the SQL portable.
  - **Snowflake** is added when the first Snowflake client arrives.
  - Use dbt's cross-database macros (`dbt.dateadd`, `dbt.datediff`, `dbt.type_*`). Gaps get engine macros using `adapter.dispatch`: hashing (for an optional suggested split, §10), month differences.
  - **Passing on DuckDB is not proof of portability.** DuckDB accepts SQL that BigQuery rejects, so every engine change is also built on BigQuery before release. Known traps (all hit during step C):
    1. Duplicate column names, e.g. `select x.*, y.col` where `x.*` already has `col` (DuckDB silently renames).
    2. `GROUP BY` on a literal (`group by 'all'`): just omit the literal.
    3. Parameterized types in `CAST` (`cast(x as numeric(18,2))`): use `pocore_helpers__type_money()`.
    4. A CTE with the same name as its column (`select current_year from current_year` is a struct on BigQuery).
    5. `dbt.generate_series` yields decimals on BigQuery: cast to `dbt.type_int()` when used as a year or count.
    6. Jinja: a SQL `--` comment right before a `{%-` block can swallow the following SQL (whitespace trimming).
    7. Doubled-quote escapes in string literals (`'month''s'`): BigQuery reads two adjacent literals. Reword fixed text; quote config values (e.g. test labels) with `pocore_helpers__string_literal()`.
    8. `least()` / `greatest()`: NULL handling differs (BigQuery, Snowflake and Databricks return NULL if any argument is NULL; Postgres, Redshift and DuckDB ignore NULLs), and SQL Server only has them from 2022. Use `pocore_helpers__clamp(expr, low, high)` (a plain `case`). Found in v0.2.0: `greatest(NULL, 0)` in power returned 0 on DuckDB and NULL on BigQuery.
- **D11 Z-values** (test planning, the experiment readout) come from a lookup table in the engine macro `pocore_helpers__z()` (probability → z); the report gets `test_z` from `pocore_report__settings`. SQL has no inverse-normal function and dbt Jinja has no `math` module. An α or power value not in the table fails the build clearly; add a row to support it. (Originally specified as a seed; a macro is simpler, with no seed loading or column-type issues.)
- **D12 Versioning (semantic versioning: MAJOR.MINOR.PATCH):**

  | bump | when | examples |
  |---|---|---|
  | MAJOR | existing outputs change meaning or value, or something breaks | threshold change; a column calculated differently; standard segment redefined; new **required** contract column; renamed or removed output column; **any bug fix that changes output numbers** |
  | MINOR | additions only; existing numbers unchanged | new column, flag, KPI, standard segment, optional input, finished table |
  | PATCH | no output value changes | docs, performance, crash fixes, a new warehouse's dispatch macro |

  - Clients pin an **exact tag** in `packages.yml` (`revision: v1.3.0`), never a branch or a range. Upgrades are deliberate.
  - `CHANGELOG.md` says which numbers change on every breaking release.
  - The contract is versioned with the engine, not separately.
  - **`0.x` until the first real client;** breaking changes are free before then. **`1.0.0` = the first client's phase 1 starts.**
- **D13 Naming** (revised for v0.2.0 and the semantic layer; the table type added to finished names in v0.24.0):

  | kind | format | examples |
  |---|---|---|
  | finished table (what clients read, schema `pocore`) | `pocore__<type>__<grain>`; type is entity, event, snapshot, cohort, interval or bridge (DESIGN_pre_1_0.md §1) | `pocore__entity__person`, `pocore__snapshot__person_month_end` |
  | internal step (schema `pocore_internal`) | `pocore_<layer>__<grain>`; layers input, base, rollup | `pocore_input__gifts`, `pocore_base__gift`, `pocore_rollup__person__month_end_lookback` |
  | admin | `pocore_admin__<name>` | `pocore_admin__health` |
  | macro | `pocore_<kind>__<name>` | `pocore_client_config__module`, `pocore_helpers__clamp` |
  | client view over a finished table | `foundation__<type>__<grain>` | `foundation__snapshot__person_month_end` |
  | the client's own model at an engine grain | `client_<thing>` | `client_segments`, `client_people` |

  **Date naming (one term, one meaning):**

  | name | means |
  |---|---|
  | `as_of` | data through: yesterday (D3) |
  | `month_end_date` | the month-end a row describes, in the rollups and finished tables alike; the latest is the last month-end on or before `as_of`. In the lookahead it is also the start (anchor) of every outcome window |
  | `outcome_window_days` / `<N>d` | the follow-up period: "did they give within N days after the month-end?" A segment's primary one is `primary_window_days` in its saved query's meta |

  - Package `po_core`. Every engine model and macro starts `pocore`, so none collides with a client model.
  - **No `config()` blocks in engine model files** for schema, alias or materialization (§2a).
  - **Conform vs input:** conform (client side) *does* the standardizing; input (engine side) only *checks* the result and rejects anything that doesn't fit.

---

## 8. Open questions

Settled ones are in §7 and the CHANGELOG. Still open:

- Turning **gift** attributes (campaign, appeal, payment method) into person-level facts beyond what a client column
  or `client_people` can do, and time-aware (`valid_from` / `valid_to`) attributes (§6.3).
- Two runs for individual and household views (§6.0 rule 2): build when a client asks.
- The review list in `STUDY_GUIDE.md` §5 (calendar "YTD", the experiment population, `is_partial_year` on the
  year-end day ...): fix, document or accept each.

---

## 9. Out of scope (for now)

- Running tests (assignment, treatment lists, simulation): the client's tools do it; the engine reads the result (§10).
- Optional inputs not built: `recurring_schedules`, `contactability_events`, `sends`, attribute history.
- Identity resolution beyond the client's chosen `person_id`.
- Multi-currency; source-system conform templates (e.g. an NPSP package).

---

## 10. Experiments (assignment is an INPUT)

**Decided 2026-11-18, built in v0.18.0.** The engine does not run tests and does not create or store who is on which
side. People run tests in their own tools (CRM campaign members, an email platform's holdout, a mail house's split),
and the assignment comes back as an optional **contract input**. The engine stays a pure function of its inputs (D9).

- **Input** (`experiment_assignments_model`, turns the experiment module on): one row per test × person:
  `experiment_id`, `person_id`, `arm` (`test` / `control`: the control is whatever would normally have happened),
  `assigned_date`. It records intended treatment, not receipt. Two sides only: a three-version test is sent as two
  tests sharing the control people.
- **What was decided before launch** (pre-registration) is config, `module__experiment.tests`: `id`, `label`,
  `measure`, `window_days`, `control_pct`, optional `segment_id`; and `alpha`. Results always use these values;
  changing them after seeing data means a new test, never a re-read.
- **Readout** (`pocore__entity__experiment`, saved query `experiment_results`): the same outcome definitions as §4, anchored
  on `assigned_date` instead of a month-end; finished numbers only (null until `result_date` = last assigned date +
  window has passed).
- **The engine checks the input instead of trusting it:** `is_split_as_intended` (actual control share within
  `split_tolerance` of `control_pct`), `is_balanced` (both sides gave at the same rate in the 365 days before the
  list: a hand-picked control shows up here), `is_trustworthy` (both).
- **Not built:** "no person in two active tests", contamination (needs contact history), a deterministic suggested
  split (hash of `person_id` + `experiment_id`). Person merges after launch: the merge map is a conform requirement
  (§6.0 rule 4).
