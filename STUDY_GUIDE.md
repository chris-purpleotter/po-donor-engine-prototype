# po_core study guide

A guided review of the engine, the demo client and the report, end to end, in nine sessions of 45-90 minutes. It is
written for you as the owner: you set the design and know the domain, but most of the code was written for you. The
goal is to own it: to be able to defend every number, and to spot what is wrong.
For a first pass through every layer, follow one number end to end in [READING_GUIDE.md](READING_GUIDE.md).

| Repo | Path | What it is |
|---|---|---|
| Engine | `po-donor-engine-prototype/` | the dbt package `po_core`; `integration_reference/` is the client starter kit |
| Demo client | `demo-client/` | staging, identity and conform over `demo-data-gen`'s source data; its copy of the reference files |
| Report | `pocore-insights/` | `src/pocore_insights/` (cli, semantic, data, planning, guard, build, tables, template.html), RECIPES.md |

References are to files and model names, not line numbers. Every name and fixture answer here was checked on
2026-12-15 (engine after 0.21.0, branch `docs-pass`).

---

## 1. The big picture

```mermaid
flowchart LR
    subgraph client["Client dbt project (meaning, and owns the semantic layer)"]
        CONF["conform_people / conform_gifts<br/>(conform_spend, test assignments)"]
        FND["foundation__* views<br/>+ semantic models, metrics,<br/>saved queries (copied)"]
        SEG["client_segments, client_people"]
        CFG["vars: po_core:"]
    end

    subgraph engine["po_core (same maths for everyone)"]
        IN["1__input: pocore_input__*<br/>(contract: views + tests)"]
        ENT["2__base<br/>person, gift, touch, activity"]
        ROLL["3__rollup<br/>month-end lookback / lookahead"]
        FIN["4__finished + modules' finished/<br/>schema pocore: pocore__*"]
        ADM["9__admin<br/>health, reconciliation"]
    end

    subgraph report["pocore-insights"]
        CLI["MetricFlow saved queries → data.py<br/>guard.py → build.py"] --> HTML["Supporter Insights.html"]
    end

    CONF --> IN --> ENT --> ROLL --> FIN --> FND
    FND --> SEG
    CFG -.-> engine
    IN --> ADM
    FND --> CLI
    SEG --> CLI
```

**The scope rule.** *Conform* is where the meaning of a client's data lives: what a channel is, which gifts are
recurring, which gifts count (`is_kpi_eligible`), who is the same person. It is written per client and is the first
place to look when a number seems wrong. *The engine* is the same definitions for every client: lapsed means 366-730
days, a qualifying gift, a cost-allocation rule. It checks inputs against the contract and never reinterprets them.
*The semantic layer* (the client's copy of `integration_reference/`) counts and sums: every number on the report is
a MetricFlow saved query an analyst can rerun. The extension rule, SPEC §6.7: a fact that needs a person's history is
engine logic; a fact that one month-end row can answer is a client column; counting is MetricFlow.

---

## 2. Order of study

### Setup (once, 10 min)

```bash
cd /Users/cw/Projects/po/po-donor-engine-prototype/integration_tests
uv run --project .. dbt deps  --profiles-dir .
uv run --project .. dbt build --profiles-dir .
# then, for any exercise:
uv run --project .. dbt show --profiles-dir . --limit 100 --inline "select ... from {{ ref('MODEL') }} where ..."
uv run --project .. python explore/run.py 03                   # canned walkthrough queries (explore/01..05)
uv run --project .. mf query --saved-query donor_movement_by_year   # any saved query
```

The fixture is 11 people (D01-D11) and 18 raw gifts in `integration_tests/seeds/`, with `as_of: '2026-09-30'` in
`integration_tests/dbt_project.yml`. Keep `seeds/raw_donors.csv` and `seeds/raw_gifts.csv` open the whole time:
almost every exercise is "predict from the CSV, then check". DuckDB locks the file, so don't query while a build is
running. On DuckDB the schemas are `main` (the client's models: foundation views, segments), `main_pocore` and
`main_pocore_internal`.

---

### Session 1: config and contract (60 min)

**Goal:** know what a client controls, what the engine fixes, and what goes into the contract.

**Read, in order**
1. `README.md`, then `VISION.md` (the frame), then SPEC §1, §2, §6.0-§6.2.
2. `dbt_project.yml`: the folder → schema / tag mapping and the commented `vars: po_core:` block (every client setting with its default).
3. `macros/client_config/pocore_client_config__module.sql` (module defaults, unknown keys rejected, the migration guard) and `pocore_client_config__module_enabled.sql`.
4. `macros/engine_config/`: `pocore_engine_config__kpi_windows`, `__active_days`, `__lifecycle_stages`, `__measures`, `__bands`, `__version`.
5. `models/1__input/pocore_input__people.sql`, `pocore_input__gifts.sql`, `pocore_input__spend.sql`, and `models/1__input/_schema.yml` (contract tests; generic tests in `tests/generic/`). Then `macros/client_config/pocore_client_config__client_columns.sql` (the client's own columns).
6. The conform layers side by side: `integration_tests/models/conform/*.sql` (small, hand-made) and `demo-client/models/conform/*.sql`.

**What to look for**
- Engine constants vs client vars. KPI windows, the 365-day "active" line, stages and engine bands are constants (they become column names or shared meaning). `recurring_active_days`, `revenue_cap`, `fiscal_year_start_month` and `snapshot_lookback_months` are client vars. Ask whether each deserves to be one (sharp edge 5).
- Errors: `exceptions.raise_compiler_error("po_core: ...")`, almost all in `client_config` macros.
- The input layer checks; it doesn't clean. Conform labels gifts and never drops revenue (pledges and lost opportunities aren't revenue, so conform filters them).
- Any column on the client's people / gifts model that isn't a contract column is the client's own and is copied onto `pocore__entity__person` / `pocore__event__gift`. A name clash with an engine column stops the build.

**Self-check**
1. Where does the default for `module__cohort.survival_months` live, and what happens if a client writes `survival_month`?
2. How does the engine know what date the data runs through?
3. Why are KPI windows not a client var?
4. A client has a gift row marked `Pledged`. Should it reach `pocore_input__gifts`?
5. What does `pocore_input__spend` contain when `spend_model` is null, and why isn't it just empty?
6. D11 is in `raw_donors.csv`. Is D11 in `pocore__entity__person`?

<details><summary>Answers</summary>

1. Only in `pocore_client_config__module`'s `defaults` dict. A typo stops the build and lists the real settings.
2. D3: as_of = yesterday, automatically (`pocore_client_config__as_of_date`). The var `as_of` exists only so the tests can freeze "today".
3. Each window becomes a column (`gave_90d` ...), and standard columns are identical for every client.
4. No. Conform decides what counts as revenue (the fixture's conform keeps `Closed Won` and `Refunded`). Ineligible revenue stays in with `is_kpi_eligible = false` and an `exclusion_reason`; non-revenue never enters.
5. A `select 1 as placeholder` stub, and the model is disabled. dbt parses disabled models, so the `ref()` to a spend model that doesn't exist must not be compiled (sharp edge 2).
6. No. D11 was created 2026-10-20, after as_of: it is in `pocore_input__people` (the input as delivered) but not in `pocore_base__person` or anything after it. `pocore_admin__health` still counts 11 donors in the input.
</details>

**Exercise.** In `integration_tests/dbt_project.yml`, add `module__cohort: {survival_month: [2]}` (typo) and run
`dbt compile --profiles-dir .`. Read the error, then revert. Then predict which fixture gifts get
`is_kpi_eligible = false` and why, and check with
`dbt show --inline "select gift_id, is_kpi_eligible, exclusion_reason from {{ ref('pocore_input__gifts') }} where not is_kpi_eligible"`.

---

### Session 2: gifts → event → rollups (90 min)

**Goal:** understand the engine's gift definitions and the two time directions. This is the core of the engine.

**Read, in order**
1. `models/2__base/pocore_base__gift.sql` + `models/2__base/_schema.yml`: the as_of cut, `is_qualifying`, `is_recurring_payment`, `is_first_recurring_payment`, `gift_number`, `is_reactivation_gift`.
2. `models/2__base/pocore_base__person.sql`.
3. `models/3__rollup/pocore_rollup__person__month_end_lookback.sql`: month-ends → person × month-end → gifts on or before → flags → `lifecycle_stage`.
4. `models/3__rollup/pocore_rollup__person__month_end_lookahead.sql`: gifts strictly after the anchor, per window; `is_complete_Nd`; `revenue_Nd` clamped (`pocore_helpers__clamp`).
5. `macros/columns/pocore_columns__person_month_end.sql`: the list of *lookback* columns, the menu for segment rules.
6. `models/4__finished/pocore__snapshot__person_month_end.sql`: both directions joined, plus the stage tenure CTEs (`stage_changes` → `stage_runs` → `stage_tenure`).
7. `integration_tests/explore/02_gift.sql`, `03_snapshot_backward.sql`, `04_outcomes_forward.sql`; `integration_tests/tests/assert_data_through.sql` (G018, D11 and a spend row after as_of stay out).

**What to look for**
- **Lookback vs lookahead.** Lookback: `gift_date <= month-end`. Lookahead: `gift_date > anchor and <= anchor + N`. Same rows, two directions. The month-end is "today" for that row.
- What counts as "gave": one-time gifts plus the first payment of a schedule. Routine monthly payments never count, so sustainers are measured with `retained_Nd`.
- Refunds: amounts are net; counts and recency ignore refunds (D4, D6).
- The stage `case` order: sustainer > new > active > lapsed > deep_lapsed > prospect.
- Stage tenure is a gaps-and-islands calculation over the person's earlier month-ends: the reason it is engine logic (SPEC §6.7). `is_stage_entered_before_data` marks runs whose start the engine can't see.

**Self-check**
1. D05's sign-up is 2026-07-01. What are `gave_30d` and `gave_90d` at the 2026-05-31 anchor?
2. Why is there no `retained_30d`?
3. A donor gives $100 on 2025-01-05 and is refunded on 2025-01-20. What is `days_since_last_gift` at 2026-09-30, and their stage?
4. Which gifts feed `net_giving_lifetime`?
5. Is `net_giving_ytd` fiscal or calendar?
6. How do you count people who *became* lapsed at a month-end, and why not `previous_lifecycle_stage <> 'lapsed'`?

<details><summary>Answers</summary>

1. 0 and 1 (31 days after the anchor). At 2026-06-30, `gave_30d` = 1.
2. `retained` looks for a recurring payment in the last `recurring_active_days` (45) of the window, using only gifts after the anchor, so the window must be longer than 45 days. The list is fixed at 90/180/365.
3. Recency ignores the refund: 633 days, `lapsed`, with `net_giving_lifetime` = 0. That is D06 in the fixture.
4. KPI-eligible gifts on or before the month-end, refunds included as negative amounts.
5. Calendar (`extract(year ...)`), not `pocore_helpers__fiscal_year` (sharp edge 3).
6. `lifecycle_stage = 'lapsed' and months_since_stage_entered = 0`. `previous_lifecycle_stage` is null at a person's first month-end, so `<>` drops them.
</details>

**Exercise.** Predict, for every person at 2026-09-30, `lifecycle_stage`, `days_since_last_gift`,
`net_giving_lifetime` and `months_since_stage_entered`. Then run:
```sql
select person_id, lifecycle_stage, days_since_last_gift, net_giving_lifetime, months_since_stage_entered, stage_tenure_band
from {{ ref('pocore__snapshot__person_month_end') }} where month_end_date = '2026-09-30' order by 1
```
Expect D01 lapsed (659 days, $125, 9 months), D04 lapsed and entered this month (0), D06 lapsed ($0), D08 prospect
(its only gift is an ineligible grant), D10 lapsed (486 days: the $5,000 capital gift is ineligible). Then read
`integration_tests/tests/assert_stage_tenure.sql` and check one row by hand.

---

### Session 3: finished tables and the client's foundation (45 min)

**Goal:** know the finished tables, why they only describe (never summarise), and how the client's foundation and
semantic layer sit on top.

**Read, in order**
1. SPEC §3 and §6.5, then `DESIGN_foundation_semantic.md` (why MetricFlow, why the semantic YAML is the client's).
2. `models/4__finished/pocore__entity__person.sql`, `pocore__event__gift.sql` (`stage_at_gift`: the month-end *before* the gift), `pocore__entity__date.sql`, `pocore__event__spend.sql`, `pocore__cohort__person_acquisition.sql`, and `models/4__finished/_schema.yml`.
3. `integration_reference/`: `foundation__entity__person.sql` + `.yml` (a one-line view and its semantic model), `_foundation__metrics.yml`, `_foundation__saved_queries.yml`.
4. `integration_tests/models/client_people.sql` + `.yml`: a client model at the person grain (SPEC §6.7).

**What to look for**
- Facts are labelled by how they add up. `pocore__event__gift` sums freely. `pocore__snapshot__person_month_end` is a moment: sum across people at one month-end, never across month-ends.
- Attributes aren't copied onto facts: MetricFlow joins `person` on `person_id`.
- `pocore__entity__date.is_latest_month_end` is "now".
- The client never edits a `foundation__*` view; their own facts go in `client_*` models at an engine grain.

**Self-check**
1. Why is `stage_at_gift` taken from the *previous* month-end?
2. Can you sum `net_giving_12m` over 12 month-ends to get annual giving?
3. Where would a new engine-wide person column (say an age band from birth date) be computed? And a client-only one?

<details><summary>Answers</summary>

1. The month-end that includes the gift already reflects it (a first gift would show as "new"). The stage before the gift is the leakage-safe "who gave".
2. No. It is a rolling total. Use `giving_by_month` (gifts by date).
3. Engine-wide: `pocore_base__person`, a test, a MINOR release. Client-only: a column on their conform people model (raw) or in `client_people` (worked out from the foundation), plus a `dimension:` line.
</details>

**Exercise.** Predict `stage_at_gift` for G007 (D05's first monthly payment, 2026-07-01; D05 was created 2024-02-20
with no gifts before), then check it in `pocore__event__gift` (answer: `prospect`). Run
`mf query --saved-query giving_by_month --explain` and read the SQL MetricFlow writes.

---

### Session 4: segments and test planning (90 min)

**Goal:** be able to explain how a segment is defined, how its numbers are counted, and every number in test planning.

**Read, in order**
1. SPEC §5a, §6.7 and §3.1.
2. The standard segment columns (`is_std_*`) at the end of `models/4__finished/pocore__snapshot__person_month_end.sql`, `is_segment_population` in `models/2__base/pocore_base__person.sql`, then the stage list in `macros/engine_config/pocore_engine_config__lifecycle_stages.sql` (each stage's `primary_kpi`, `primary_window_days`).
3. `integration_tests/models/client_segments.sql` + `client_segments.yml` (custom segments; label = description, settings in `config.meta`).
4. `macros/sql/pocore_sql__segment_planning.sql` (`pocore_sql__segment_list`, then the CTEs: `segment_rows`, `segment_months`, `flagged`, `pooled`, `sized`), `macros/sql/pocore_sql__planning_periods.sql` (which month-ends are pooled) and `models/4__finished/pocore__entity__segment.sql`. Then `macros/client_config/pocore_client_config__test_z.sql` and `macros/helpers/pocore_helpers__z.sql`; `models/4__finished/pocore__entity__build.sql` stores the settings.
5. `integration_tests/explore/05_segments.sql`; `integration_tests/tests/assert_segment_membership_2026_09_30.sql`, `assert_segment_baselines.sql`, `assert_segment_planning.sql`; `pocore-insights/scripts/check_engine_fixture.py`.

**What to look for**
- The population filter (`is_segment_population`: individuals, not deceased) is in *every* segment column.
- A rule uses only as-of columns, never outcomes.
- Only finished windows are pooled. Same season = finished month-ends 11-13 months before the latest; for a 365-day window those can't be finished yet, so `planning_basis` falls back to `recent`. Work out why.
- `value_per_point = people × 0.01 × revenue gap`, where the gap is observational (successes' revenue minus the rest), not causal. Decide whether the page's wording is honest about that.

**Self-check**
1. At 2026-09-30 there are two prospects (D07, D08) but `std_prospect` has 1 person. Why?
2. Where would "lapsed less than 6 months" go, and does it need an engine release?
3. What does `is_testable = false` mean in plain words?
4. What happens if a `client_segments` column isn't named `is_cust_*`?

<details><summary>Answers</summary>

1. D08 is an organisation; the population is individuals only. (Likewise D09 is deceased, so `std_deep_lapsed` has 1 person, D02, not 2.)
2. A `client_segments` column, `is_segment_population and lifecycle_stage = 'lapsed' and months_since_stage_entered < 6`, with a description and, if not the defaults, `primary_kpi` / `primary_window_days` in its `config.meta`. No engine release; `foundation__entity__segment` picks it up on the next build.
3. The smallest lift a test could prove is more than `max_plausible_relative_lift` (default +50% relative) of the planning rate, so the test would almost certainly come back inconclusive.
4. The build stops at compile (`pocore_sql__segment_list`): every column besides the keys must be a segment.
</details>

**Exercise.** Predict who is in `std_lapsed` at 2026-09-30 (answer: D01, D04, D06, D10), then check with
`explore/run.py 05` (4). Then by hand: p = 0.10, n = 10,000, holdout 15%, α 0.05, power 0.8 (z total = 1.959964 + 0.841621 = 2.801585).
Detectable lift ≈ 2.8016 × sqrt(0.09 × (1/8500 + 1/1500)) ≈ 0.0235, i.e. 10% → 12.35%. Find the same formula in
`pocore_sql__segment_planning` (`sized`) and in `detectableLift` in `template.html`.

---

### Session 5: movement (the year-by-year waterfall) (60 min)

**Goal:** be able to rebuild the Scoreboard by hand.

**Read, in order**
1. `models/5__modules/movement/finished/pocore__snapshot__person_fiscal_year.sql` (status rules in the header and the `giving_years` / `giving` CTEs, same-period columns; one row per person × fiscal year: `movement_status`, `amount_given`, last year's, `is_partial_year`).
2. The saved queries `donor_file_by_year` and `donor_movement_by_year` in `integration_reference/_foundation__saved_queries.yml`, and `_years` in `pocore-insights/src/pocore_insights/data.py`.
3. `macros/helpers/pocore_helpers__fiscal_year.sql`; then the RECIPES.md "Scoreboard" section.

**What to look for**
- The identity: `revenue = last_year_revenue + upgrade − downgrade − lost + new + reactivated`. Convince yourself it must hold.
- Statuses: New = first gift ever **or** a 5+ year gap; Reactivated = 2-4 year gap. A *different* reactivation from `is_reactivation_gift` (sharp edge 4).
- Movement includes deceased individuals but excludes organisations; segments exclude both.
- Same-period: as_of moved into each fiscal year. "Lost" in a partial year means "not yet this year".

**Self-check**
1. D06 gave $60 and was refunded. Is D06 a 2025 donor? With what amount?
2. When is the history too short to trust "New"?
3. If as_of = 2026-12-31 (calendar FY), is 2026 `is_partial_year`?

<details><summary>Answers</summary>

1. Yes, `New`, with `amount_given` 0: the year has a real (non-refund) gift (sharp edge 6).
2. When the year is fewer than 5 years after the first year of data: a returning donor with no visible history looks new.
3. Yes: `is_partial_year` is `fiscal_year = FY(as_of)` even on the year's last day (sharp edge 8).
</details>

**Exercise.** From `raw_gifts.csv`, fill in 2025 by hand: donors, new, second year, lost, revenue and every bridge
term. Then run `mf query --saved-query donor_movement_by_year`. (Expect 3 New (D04, D06, D10) $290, 1 Second year (D03)
$150 vs $100 last year, 1 Lost (D01, −$75): 440 = 175 + 50 − 75 + 290.)

---

### Session 6: cohorts (first gift, monthly, payback) (75 min)

**Goal:** understand the cohort tables, the 95th-percentile cap, cost allocation and "finished only".

**Read, in order**
1. `models/5__modules/cohort/finished/pocore__cohort__person_donor_age.sql` (windows `[first_gift_date, +N months)`, `is_observed`, `cap_amount`).
2. `pocore__cohort__person_sustainer_month.sql` (month 1 = the first recurring payment's month) and `pocore__cohort__person_lead_age.sql`.
3. `models/4__finished/pocore__cohort__person_acquisition.sql` (spend ÷ new donors per channel × fiscal year; always that arithmetic, no per-person cost) and `cohort/finished/pocore__cohort__channel_payback.sql`.
4. The saved queries `new_donor_value_by_age`, `monthly_donor_retention_by_year`, `channel_payback`.
5. Tests: `assert_spend_allocation.sql`, `assert_channel_payback.sql`.

**What to look for**
- `age_months` means different things: calendar months of life for monthly donors (1 = the start month), the end of a window of N months for first-gift cohorts.
- Two caps not to confuse: `revenue_cap` (fixed dollars, on outcomes and experiments) and the cohort cap (95th percentile per cohort-year × age).
- Spend for a channel-year with no new donors isn't allocated; spend channel names must match `people.acquisition_channel` exactly.

**Self-check**
1. D05's cost is $500 and D01 has none. Why?
2. Why does `pocore__cohort__channel_payback` show null instead of a partial number?

<details><summary>Answers</summary>

1. Cost is the channel's fiscal-year spend ÷ its new donors: D05 is Face to Face 2026's only new donor ($500 of spend), and there is no Web spend in 2023, so D01 has no cost. There is no per-person cost (removed in 0.24.0).
2. "Finished numbers only": a value must cover every donor in the row; otherwise the report says "not yet".
</details>

**Exercise.** Predict `pocore__cohort__channel_payback` for Web 2025 (2 donors; spend 300 → $150 each; raised by month 3 =
(40 + 0) / 2 = $20; not paid back). Check with `select * from {{ ref('pocore__cohort__channel_payback') }}`.

---

### Session 7: experiments (60 min)

**Goal:** be able to read a test result and judge the statistics and checks.

**Read, in order**
1. SPEC §10.
2. `models/1__input/pocore_input__experiment_assignment.sql`, `macros/client_config/pocore_client_config__experiment_tests.sql`.
3. `models/5__modules/experiment/finished/pocore__cohort__person_experiment.sql` (outcome anchored on `assigned_date`, `gave_before`).
4. `pocore__entity__experiment.sql` (pooled SE, `result`, `extra_revenue`, `is_split_as_intended`, `is_balanced`).
5. `integration_tests/tests/assert_experiment_readout.sql` (hand-worked numbers in the header).

**What to look for**
- The engine never draws a split: assignment is an input (D9).
- `is_finished` needs the *last* list date + window ≤ as_of, and people on both sides.
- Interval: `rate_difference ± z × sqrt(p_pooled(1−p_pooled)(1/n_t + 1/n_c))`, z from `module__experiment.alpha`. A pooled SE is usual for a test of no difference, less so for an interval (sharp edge 7).
- The balance check is itself a significance test on `gave_before`.

**Self-check**
1. `ye_2024`: rates 0.5 vs 0.0. Why "no_difference"?
2. `monthly_2026` has 1 person per side for an intended 20% control. Which checks fail?
3. What happens to assignments for a test that isn't in `module__experiment.tests`?

<details><summary>Answers</summary>

1. Two people a side: the range is −0.349 to 1.349, which includes 0.
2. `is_split_as_intended` (50% vs 20%), so `is_trustworthy` is false. `is_balanced` passes (tiny n). The result is `not_finished`.
3. They are dropped (inner join to the configured tests).
</details>

**Exercise.** Recompute `ye_2024`'s `difference_low` / `difference_high` from the test header, then
`mf query --saved-query experiment_results`.

---

### Session 8: the report (75 min)

**Goal:** trace any number on the page to a saved query, a filter and arithmetic, and know which maths happens where.

**Read, in order**
1. `pocore-insights/README.md`, then `RECIPES.md` (every number's recipe).
2. `src/pocore_insights/cli.py` → `semantic.py` (one dbt parse, one connection, MetricFlow) → `data.py` (`load`: settings from `pocore_report__settings`, one reader per saved query, `_cube`) → `guard.py` (privacy stop, warnings) → `build.py` → `template.html` (`detectableLift`, `renderBuild`, `renderBridge`, `renderCost`).
3. `tables.py` (the `tables` command: saved queries and `segment_planning` written to the warehouse for BI tools).
4. Compare `__init__.py` (`ENGINE_MIN` / `ENGINE_BELOW`) with `macros/engine_config/pocore_engine_config__version.sql`.

**What to look for**
- The report holds no credentials: dbt's profile does the connecting.
- Saved queries have no order: the readers sort their rows, so the same data gives the same file.
- What the browser computes: the "Try a different segment" cube re-sums, rates, value per point, detectable lift and testable (sharp edge 9).
- Privacy: `guard.py` stops if more than 10% of people sit in cube cells below `min_group_size`. Small cells are hidden on screen but are still in the file.

**Self-check**
1. The report shows "Giving this year". Which saved query and column?
2. A client sets `module__insights.max_plausible_relative_lift: 0.3`. Does "Big enough to test" follow, on "Your segments" and on "Try a different segment"?
3. Where does `test_z` come from?

<details><summary>Answers</summary>

1. `donor_file_by_year` (read in `_years`), the picked fiscal year.
2. Yes, on both since pocore-insights `report-settings`: `foundation__entity__segment.is_testable` and `renderBuild` (`M.max_relative_lift`) read the same setting. Before that the page hard-coded 0.5 (sharp edge 9).
3. `pocore_report__settings`: z(1 − alpha/2) + z(power), via `pocore_helpers__z`. 2.801585 at the defaults.
</details>

**Exercise.** Pick three numbers on a built report (one Scoreboard bar, one Acquire cost, one test-planning lift).
For each, write the RECIPES.md recipe and the `mf query` behind it, and say whether the browser does any arithmetic.

---

### Session 9: testing and release workflow (60 min)

**Goal:** know what is tested, what isn't, and how a version reaches the demo and the report.

**Read, in order**
1. SPEC D9-D12 (idempotence, warehouses and the trap list, z lookup, versioning) and `CHANGELOG.md`.
2. `tests/generic/*.sql` (refund sign, recurring has schedule, suspected unlinked recurring, exclusion reason, unique combination).
3. `integration_tests/tests/`: skim the headers of `assert_lifecycle_stages_2026_09_30.sql`, `assert_kpi_outcomes.sql`, `assert_stage_tenure.sql`, `assert_segment_baselines.sql`, `assert_certified_tables.sql`, `assert_reconciliation_and_health.sql`.
4. `integration_tests/scripts/check_saved_queries.py` + `saved_query_expectations.yml`; `pocore-insights/scripts/check_engine_fixture.py`.
5. `models/9__admin/pocore_admin__health.sql`, `pocore_admin__reconciliation.sql`.
6. Release mechanics: `dbt_project.yml` `version` + `pocore_engine_config__version` + git tag `vX.Y.Z-prototype`; `demo-client/packages.yml` pins it; the report checks it in `__init__.py`.

**What to look for**
- Integration tests are hand-calculated "zero rows = pass" tests. Check that the header arithmetic is independent of the SQL under test.
- The saved-query check and the pocore-insights check run *after* `dbt build`; `dbt build` alone doesn't run them.
- DuckDB passing is not proof (D10): each change is also built on BigQuery (demo-client, `--target dev`).
- Health vs tests: tests stop the build; `pocore_admin__health` lists what's allowed but needs a human look.

**Self-check**
1. Which places hold the engine version, and which does the report read?
2. Why can't the integration tests switch on the experiment module's tests with `module_enabled('experiment')`?
3. Name two behaviours no fixture covers.

<details><summary>Answers</summary>

1. `dbt_project.yml` `version`, `pocore_engine_config__version()` and the git tag. The report reads `engine_version` from `pocore_report__settings` (the macro).
2. From the client project, `var('experiment_assignments_model')` isn't visible (it's under `po_core:`), so the switch reads as off there (sharp edge 1).
3. Any two of: downgrades or a `Reactivated` status in movement; band labels with apostrophes on BigQuery; a non-calendar fiscal year (the fixture uses 1); more than one monthly donor.
</details>

**Exercise.** Write a hand-calculated test on paper (don't commit): "D03 is `active` at 2026-09-30 with
`gift_count_12m` = 1, `net_giving_12m` = 150", in the style of `assert_lifecycle_stages_2026_09_30.sql`. Then list
what you'd add to the seeds to cover a downgrade.

---

## 3. Key concepts glossary

| Term | Meaning | Where |
|---|---|---|
| **as_of** | Data through: yesterday. Nothing dated after it enters the engine (gifts after it are only in reconciliation). A window is complete only if it ends by then. | `pocore_client_config__as_of_date` |
| **Month-end** | Each of the last `snapshot_lookback_months` month-ends ≤ as_of. Called `month_end_date` everywhere, rollups included (0.24.0). Lookback ≤ month-end, lookahead > it. | `pocore_rollup__person__month_end_lookback` / `_lookahead` |
| **KPI-eligible** | The gift counts toward giving behaviour (conform decides, in plain SQL; suggested default `cash`, `pledge_payment`, `daf`). Ineligible gifts stay in with `exclusion_reason`. | conform (`conform_gifts`) |
| **Qualifying gift** | Counts as "gave": eligible, not a refund, and one-time **or** the first payment of a recurring schedule. | `pocore_base__gift.is_qualifying` |
| **Lifecycle stage** | One per person per month-end, first match wins: sustainer, new (≤ 90 days), active (≤ 365), lapsed (366-730), deep_lapsed, prospect. | lookback rollup, `pocore_engine_config__lifecycle_stages` |
| **Stage tenure** | Months in the current stage's unbroken run; 0 = entered at this month-end. Start unknown when the run starts at the first month-end the engine sees. | `pocore__snapshot__person_month_end` |
| **Reactivation** | Two meanings. `is_reactivation_gift`: a gift more than 365 days after the previous one. Movement `Reactivated`: a 2-4 fiscal-year gap. | event gift; movement |
| **Capped revenue** | `revenue_Nd`: window revenue floored at 0, capped at `revenue_cap` (default $1,000). Not the **cohort cap** (95th percentile per cohort-year × age). | lookahead; `pocore__cohort__person_donor_age` |
| **Finished vs not yet** | A number only shows when it covers everyone it describes: `is_complete_Nd`, `is_observed`, `is_finished`, `is_partial_year`, null payback. The report prints "not yet". | throughout |
| **Bands** | Engine bands on engine columns (`first_gift_band`, `lifetime_giving_band`, `stage_tenure_band`). Client bands are a `case` in their conform model. | `pocore_engine_config__bands` |
| **Segment** | A true / false column `is_<id>` at person × month-end (`std_` on the engine's month-end table, `cust_` the client's `client_segments`); settings on the stage list or the column's `config.meta`. Test planning: `foundation__entity__segment`. Population: `is_standard_segment_population` (individuals, not deceased) for standard ones, `is_segment_population` (not deceased) for custom. | `pocore__snapshot__person_month_end`, `client_segments` |
| **Test / control** | The two sides of a client's test. The control is whatever would normally happen. | `pocore__entity__experiment` |
| **Cohort** | People who started together (first gift, first recurring payment, sign-up); membership never changes, measured by age. Segments slide; cohorts are anchored. A client cohort label is a `client_people` column. | cohort module |
| **Schemas** | `pocore`: finished tables + admin (what the client's foundation reads). `pocore_internal`: inputs, rollups, module workings (visible, unsupported). The client's own schema: foundation views, segments, semantic layer. | `dbt_project.yml` |
| **Modules** | `movement`, `cohort`: always built. `experiment`: off without `experiment_assignments_model`. `insights`: the report's settings (no tables). Off with `module__<name>: {enabled: false}`. Nothing outside a module may `ref()` into it. | `pocore_client_config__module_enabled` |
| **Conform** | Client models that reshape sources into the contract (`people`, `gifts`, optional spend and test assignments). All meaning and cleanup; identity resolution too. | client `models/conform/` |

---

## 4. Where to look when...

| Situation | Look here first | Then |
|---|---|---|
| **A number looks wrong on the page** | RECIPES.md: the saved query, filter and formula. Rerun it with `mf query --saved-query ...` (add `--explain` for the SQL). If it's right, the bug is in `data.py` (the reader) or `template.html` (browser arithmetic). | If the query is wrong: the finished table it reads (e.g. `pocore__snapshot__person_fiscal_year`), then the rollups, then **conform** ("when a number looks wrong, look here first"). `pocore_admin__reconciliation` ties gift totals to the input; `pocore_admin__health` flags patchy loads. |
| **A client wants a new column** | Raw data: a column on their conform people / gifts model, plus a `dimension:` line. Worked out from the foundation: a `client_people` (or other `client_*`) model at an engine grain (SPEC §6.7). To show it in the report: `module__insights.dimensions`. | Needs a person's history, and every client wants it: engine logic in the lookback rollup (or entity), add it to `macros/columns/`, document it, a hand-worked test, MINOR release. |
| **A new segment** | An `is_cust_<id>` column in `client_segments` (`is_segment_population and <rule>`), with a description and optional `primary_kpi` / `primary_window_days` in its `config.meta`. | A standard one for everyone: a stage in the stage list and an `is_std_*` column in `pocore__snapshot__person_month_end` (engine release); a changed rule gets its own descriptive id. |
| **A new optional input** | Follow `spend` or `experiment_assignments`: a `*_model` var defaulting to null, a `models/1__input/pocore_input__<x>.sql` with `config(enabled=...)` **and** the placeholder `if/else`. | Add it to the fixture's seeds + conform, a hand-calculated test, README "Optional inputs", SPEC §6.3. |
| **The build fails with a `po_core:` error** | Search for the message in `macros/client_config/` and model headers. The message names the setting to fix. | A contract failure (not_null, accepted_values, refund sign ...) is in `models/1__input/_schema.yml` + `tests/generic/`: fix the **conform**, not the engine. |

---

## 5. Known sharp edges worth reviewing critically

Ordered roughly by how much they could hurt. Each was checked in the code on 2026-12-15. "Verify" means reasoned
from the code, not run on a real warehouse. Decide for each one: fix, document or accept, and record it.

1. **Vars under `po_core:` are invisible from client `config()` blocks.** `pocore_client_config__module_enabled` reads `var('module__<x>')`, which a client project's nodes can't see, so called from a client it returns the defaults (experiment always off). The macro header says so. Should the switches live at the top level of `vars`, or should client tests never gate on them?
2. **Disabled models are still parsed.** Hence the placeholder `if/else` in `pocore_input__spend` and `pocore_input__experiment_assignment`. "Nothing outside a module may ref() into it" is convention only. Worth a CI job that builds with every optional module off.
3. **"YTD" and "prior year" are calendar, not fiscal.** `net_giving_ytd`, `net_giving_prior_year`, `gave_prior_year_not_ytd` use `extract(year ...)`; movement uses `pocore_helpers__fiscal_year`. For a July fiscal-year client, the month-end "YTD" won't match the Scoreboard.
4. **The same words mean different things.** "Reactivated" is a 365+ day gap on gifts but a 2-4 fiscal-year gap in movement. "New" is a first gift within 90 days for the stage, but first gift ever *or* a 5+ year gap in movement. `age_months` differs between cohort tables. Each is defensible, but the report shows several side by side.
5. **`recurring_active_days` is a client var but drives `lifecycle_stage`.** D6 says stage thresholds are fixed, yet this var changes who is a sustainer (and `std_sustainer`, `retained_*`) per client. demo-client's `conform_gifts` also hard-codes 45 days for its derived schedule breaks.
6. **Refunds and donor counts.** A fully refunded donor counts as a donor that year with $0 (D06 is "New" in 2025) and is "lapsed" rather than "prospect". A refund after an outcome window leaves "gave" at 1 (D4). Confirm these are the definitions you'd defend to a client.
7. **The experiment module reads input directly** (`pocore__cohort__person_experiment` refs `pocore_input__experiment_assignment`), unlike every other module. The interval uses a pooled SE (fine for a test of no difference; unpooled is more usual for an interval); the balance check is a significance test (about 1 in 20 fair splits will "fail"); and the experiment population isn't filtered to individuals who aren't deceased.
8. **`is_partial_year` on the fiscal year-end.** It is `fiscal_year = FY(as_of)`, so a run on the year's last day still marks it partial.
9. **The report recomputes some maths in the browser.** "Try a different segment" adds up the cube and works out rates, the revenue gap, value per point and test size in `builder.js` (pocore-insights), beside the engine's `pocore__entity__segment`; its periods are the engine's month-end flags, and `check_engine_fixture.py` runs it in node against the engine's rows. Until pocore-insights branch `report-settings`, the page and the cube had their own copies of `baseline_recent_anchors` (3), `max_plausible_relative_lift` (0.5) and `baseline_instability_threshold` (25%); they now come from `DATA.meta`. Still open: the copied rule snippet escapes apostrophes by doubling them (`''`), SPEC D10 trap 7 on BigQuery.
10. **Warehouse portability.** Column names like `month` (spend), `value`, `period` are fine on DuckDB / BigQuery; check Snowflake, Databricks and SQL Server reserved words before claiming portability. `dbt.type_float()` is 4 bytes on DuckDB (pocore-insights' `segment_planning` uses double there). Verify on each target.
11. **Channel definitions.** Spend allocation needs spend channel names to match `people.acquisition_channel` exactly; unmatched spend is silently unallocated (VISION wants a failing check; not built).
12. **`pocore-insights tables` on DuckDB doesn't replace an existing table** (dbt-duckdb's `create_table_as`), unlike BigQuery. A second run on DuckDB needs the tables dropped first.
