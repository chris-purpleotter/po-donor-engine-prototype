# po_core study guide

> **Out of date since 0.20.0:** written for 0.19, when the report read certified summary tables. Many tables named
> here were removed; CHANGELOG.md lists what replaces each one.

A guided review of three repos, end to end, in nine sessions of 45-90 minutes each. It is written for
you as the owner: you set the design and know the domain, but most of the code was written for you. The
goal is to own it: to be able to defend every number, and to spot what is wrong.

| Repo | Path | What it is |
|---|---|---|
| Engine | `po-donor-engine-prototype/` | the dbt package `po_core` (v0.19.0) |
| Demo client | `po-nonprofit-analytics/` | synthetic data, conform models, `vars: po_core:` config |
| Report | `pocore-insights/` | `src/pocore_insights/` (cli.py, data.py, guard.py, build.py, template.html), RECIPES.md |

References are to files and model names only, not line numbers: other edits are going on in parallel.
Every name cited here existed when this guide was written (engine v0.19.0, report 0.15.0).

---

## 1. The big picture

```mermaid
flowchart LR
    subgraph client["Client dbt project (meaning)"]
        RAW["sources / synthetic gen__*"] --> CONF["conform_people<br/>conform_gifts<br/>conform_spend<br/>conform_test_assignments"]
        CFG["vars: po_core:<br/>(dbt_project.yml)"]
    end

    subgraph engine["po_core (same maths for everyone)"]
        IN["1__input<br/>pocore_input__*<br/>(contract: cast, no logic)"]
        ENT["2__entity<br/>pocore_entity__person"]
        EVT["2__event<br/>pocore_event__gift"]
        ROLL["3__rollup<br/>..._month_end_lookback<br/>..._month_end_lookahead"]
        FND["4__foundation (schema pocore_foundation)<br/>person, gift, person__month_end,<br/>date, spend"]
        MOD["5__modules (schema pocore_internal)<br/>group (required); movement, cohort,<br/>experiment, insights (optional)"]
        CERT["certified/ (schema pocore)<br/>pocore__group, pocore__year,<br/>pocore__cohort__age, pocore__experiment ..."]
        EXP["insights exports (schema pocore)<br/>pocore_export__insights_*"]
        ADM["9__admin<br/>health, reconciliation"]
    end

    subgraph report["pocore-insights"]
        CLI["dbt show → data.py → guard.py → build.py"] --> HTML["Supporter Insights - YYYY-MM.html"]
    end

    CONF --> IN
    CFG -.-> engine
    IN --> ENT
    IN --> EVT
    EVT --> ROLL
    ENT --> ROLL
    ENT --> FND
    EVT --> FND
    ROLL --> FND
    FND --> MOD --> CERT
    MOD --> EXP
    IN --> ADM
    CERT --> CLI
    EXP --> CLI
```

**The scope rule.** *Conform* is where the meaning of a client's data lives: what a channel is, which
gifts are recurring, which gifts count (`is_kpi_eligible`), who is the same person. It is written per
client and is the first place to look when a number seems wrong. *The engine* is the same mechanics and
definitions for every client: lapsed means 13-24 months, a qualifying gift, a cost-allocation rule. It
checks inputs against the contract and never reinterprets them. A wrong definition is a versioned
change for every client, never a patch for one. *Consumers* (the report, BI tools, AI) read **certified**
tables only, plus a few exports for things that can't be certified (report settings and the
privacy-safe cube). The report filters, sums, divides and formats. See VISION.md "How it runs" and
DESIGN_v0.2.0.md §5.5 (rules 16-19).

---

## 2. Order of study

### Setup (once, 10 min)

```bash
cd /Users/cw/Projects/po/po-donor-engine-prototype/integration_tests
uv run --project .. dbt deps  --profiles-dir .
uv run --project .. dbt build --profiles-dir .
# then, for any exercise:
uv run --project .. dbt show --profiles-dir . --limit 100 --inline "select ... from {{ ref('MODEL') }} where ..."
uv run --project .. python explore/run.py 03     # canned walkthrough queries (explore/01..09)
```

The fixture is 10 people (D01-D10) and 17 raw gifts in `integration_tests/seeds/`, with `as_of: '2026-09-30'`
in `integration_tests/dbt_project.yml`. Keep `seeds/raw_donors.csv` and `seeds/raw_gifts.csv` open the whole time:
almost every exercise is "predict from the CSV, then check". Note: DuckDB locks the file, so don't run
`dbt show` while a build is running. In DuckDB the schemas get a `main_` prefix (`main_pocore`, `main_pocore_foundation`,
`main_pocore_internal`).

---

### Session 1: config and contract (60 min)

**Goal:** know what a client controls, what the engine fixes, and what goes into the contract.

**Read, in order**
1. `README.md` (the contract tables), then VISION.md, all of it (it is the frame).
2. `dbt_project.yml`: the folder → schema/tag mapping and the commented `vars: po_core:` block (every client setting with its default).
3. `macros/client_config/pocore_client_config__module.sql` (module defaults, rejection of unknown keys) and `pocore_client_config__module_enabled.sql`.
4. `macros/engine_config/`: `pocore_engine_config__kpi_windows`, `__active_days`, `__lifecycle_stages`, `__standard_groups`, `__measures`, `__bands`, `__default_kpi_eligible`, `__version`.
5. `models/1__input/pocore_input__gifts.sql`, `pocore_input__people.sql`, `pocore_input__people_attr.sql`, `pocore_input__spend.sql`, and `_pocore_input.yml` (contract tests, including generic tests in `tests/generic/`).
6. The two conform layers side by side: `integration_tests/models/conform/*.sql` (small, hand-made) and `po-nonprofit-analytics/models/conform/*.sql` (the demo's, with the derived recurring schedule id).
7. `po-nonprofit-analytics/dbt_project.yml`, the `vars: po_core:` block.

**What to look for**
- Engine constants vs client vars. KPI windows, the 365-day "active" line, stages and bands are engine constants (they become column names or shared meaning). `recurring_active_days`, `revenue_cap`, `fiscal_year_start_month` and `snapshot_lookback_months` are client vars. Ask yourself whether each var deserves to be one (see sharp edge 6).
- How errors are raised: `exceptions.raise_compiler_error("po_core: ...")`. Every validation lives in a `client_config` macro.
- The input layer casts only. The conform labels gifts and never drops revenue (pledges and lost opportunities are not revenue, so they are filtered in the conform).
- `pocore_client_config__input_model` uses a two-argument `ref(project_name, ...)`. Why that matters for a package.

**Self-check**
1. Where does a default for `module__cohort.survival_months` live, and what happens if a client writes `survival_month` (typo)?
2. Why does `as_of` have no default in the engine?
3. Why are KPI windows not a client var?
4. A client has a gift row marked `Pledged`. Should it reach `pocore_input__gifts`?
5. What does `pocore_input__spend` contain when `spend_model` is null, and why isn't it just empty?

<details><summary>Answers</summary>

1. Only in `pocore_client_config__module`'s `defaults` dict. A typo stops the build and lists the real settings.
2. D3: the engine never calls `current_date()`, so the same inputs plus the same as_of give the same outputs. The client (or `PO_AS_OF`) must say which month-end the run is for.
3. Each window becomes a column (`gave_90d` ...), and DESIGN rule 6 says standard columns are identical for every client.
4. No. Conform decides what counts as revenue (the integration conform keeps only `Closed Won` and `Refunded`). Ineligible revenue stays in with `is_kpi_eligible = false` and an `exclusion_reason`. Non-revenue never enters.
5. A `select 1 as placeholder` stub, and the model is disabled. dbt parses disabled models, so the `ref()` to the client's spend model must not be compiled when there is none (sharp edge 2).
</details>

**Exercise.** In `integration_tests/dbt_project.yml`, add `module__cohort: {survival_month: [2]}` (typo) and
run `dbt compile --profiles-dir .`. Read the error, then revert. Then, before running anything, predict which
fixture gifts get `is_kpi_eligible = false` from the conform logic and why (answer: G012, a grant →
`category_grant`; G014, D10's $5,000 → `capital_campaign`). Check with
`dbt show --inline "select gift_id, is_kpi_eligible, exclusion_reason from {{ ref('pocore_input__gifts') }} where not is_kpi_eligible"`.

---

### Session 2: gifts → event → rollups (90 min)

**Goal:** understand the engine's gift definitions and the two time directions. This is the core of the engine. Take your time.

**Read, in order**
1. `models/2__event/pocore_event__gift.sql` + `_pocore_event.yml`: `is_qualifying`, `is_recurring_payment`, `is_first_recurring_payment`, `gift_number`, `is_first_gift`, `is_reactivation_gift`.
2. `models/2__entity/pocore_entity__person.sql` (attributes, bands via `pocore_helpers__band_case`).
3. `models/3__rollup/pocore_rollup__person__month_end_lookback.sql`: snapshot dates → person × date → gifts on or before → flags → `lifecycle_stage`.
4. `models/3__rollup/pocore_rollup__person__month_end_lookahead.sql`: gifts strictly after the anchor, per window; `is_complete_Nd`; `revenue_Nd` is clamped (`pocore_helpers__clamp`).
5. `macros/sql/pocore_sql__rollup.sql` and `macros/client_config/pocore_client_config__rollups.sql` (custom `rollup_*` columns).
6. `macros/columns/pocore_columns__person_month_end.sql`: the list of *lookback* columns. This list is the reason rules can't peek.
7. `integration_tests/explore/02_gift.sql`, `03_snapshot_backward.sql`, `04_outcomes_forward.sql` (good comments, and the D05 story).

**What to look for**
- **Lookback vs lookahead.** Lookback uses `gift_date <= snapshot_date`. Lookahead uses `gift_date > anchor_date and <= anchor_date + N`. Same rows, two directions. The month-end is "today" for that row.
- **Why rules can't peek:** group rules select only `pocore_columns__person()` + `pocore_columns__person_month_end()` columns (see `pocore_group__membership__month`). Outcome columns aren't in the CTE, so a rule naming `gave_90d` fails with "column not found".
- What counts as "gave": one-time gifts plus the first payment of a schedule. Routine monthly payments never count, so sustainers get measured with `retained_Nd`.
- Refunds: amounts are net, counts and recency ignore refunds (D4, D6).
- The stage `case` order: sustainer > new > active > lapsed > deep_lapsed > prospect.
- Hard-coded numbers: `90` for "new", `365` / `730` via `pocore_engine_config__active_days()`.

**Self-check**
1. D05's sign-up is 2026-07-01. What are `gave_30d` and `gave_90d` at the 2026-05-31 anchor?
2. Why is there no `retained_30d`?
3. A donor gives $100 on 2025-01-05 and is refunded on 2025-01-20. What is `days_since_last_gift` at 2026-09-30, and what is their stage?
4. Which gifts feed `net_giving_lifetime`: eligible only, refunds included?
5. Is `net_giving_ytd` fiscal or calendar?

<details><summary>Answers</summary>

1. 0 and 1 (31 days after the anchor). At 2026-06-30, `gave_30d` = 1.
2. `retained` looks for a recurring payment in the last `recurring_active_days` (45) days of the window, using only gifts after the anchor, so the window must be longer than 45 days. The column list is fixed at 90/180/365 (`pocore_engine_config__kpi_windows('retained')`).
3. Recency ignores the refund, so it is counted from 2025-01-05 (633 days), and the stage is `lapsed`, with `net_giving_lifetime` = 0. That is D06 in the fixture.
4. KPI-eligible gifts only, with refunds included as negative amounts.
5. Calendar: it uses `extract(year ...)`, not `pocore_helpers__fiscal_year` (sharp edge 4).
</details>

**Exercise.** First predict, for every person at 2026-09-30, `lifecycle_stage`, `days_since_last_gift` and
`net_giving_lifetime` from the CSVs. Then run:
```sql
select person_id, lifecycle_stage, days_since_last_gift, net_giving_lifetime, gave_30d, is_complete_30d
from {{ ref('pocore_foundation__person__month_end') }} where month_end_date = '2026-09-30' order by 1
```
Expect D01 lapsed (659 days, $125), D06 lapsed ($0), D08 prospect (its only gift is an ineligible grant), D10 lapsed
(486 days: the $5,000 capital gift is ineligible). Then run `explore/run.py 04` and explain why D05's `gave_*` turn to 0 once
they are a sustainer.

---

### Session 3: the foundation star (45 min)

**Goal:** know the four public foundation tables and why foundation "never calculates".

**Read, in order**
1. DESIGN_v0.2.0.md §1, §2, §5 (rules 1-15), then the "v0.4.0: the pipeline" section (the step table and the foundation star).
2. `models/4__foundation/pocore_foundation__person.sql`, `pocore_foundation__gift.sql` (`stage_at_gift`: the month-end *before* the gift), `pocore_foundation__person__month_end.sql`, `pocore_foundation__date.sql`, `pocore_foundation__spend.sql`, plus `_pocore_foundation.yml`.
3. `macros/columns/pocore_columns__person.sql`.

**What to look for**
- Foundation reads entity, event and rollup, and **never input**. Only entity, event and admin read input. (Check whether the modules keep this rule: see sharp edge 8.)
- Facts are labelled by how they add up. `foundation__gift` sums freely. `__person__month_end` is a moment: sum across people at one month-end, never across month-ends.
- Attributes aren't copied onto facts: join `pocore_foundation__person` on `person_id`.
- `pocore_foundation__date.is_latest_month_end` is the report's "now".

**Self-check**
1. Why is `stage_at_gift` taken from the *previous* month-end?
2. Can you sum `net_giving_12m` over 12 month-ends to get annual giving?
3. Where would a new engine-wide person column (say an age band derived from birth date) be computed?

<details><summary>Answers</summary>

1. The month-end snapshot that includes the gift already reflects it (a first gift would show as "new"). The stage before the gift is the leakage-safe "who gave".
2. No. It is a rolling running total. Use `foundation__gift` with `foundation__date`.
3. In `pocore_entity__person` (the entity slot for engine-standard attributes), then added to `pocore_columns__person`.
</details>

**Exercise.** Predict `stage_at_gift` for G007 (D05's first monthly payment, 2026-07-01). Check it in
`pocore_foundation__gift`. (D05 was created 2024-02-20 with no gifts before: `prospect`.) Then write one query that
gives revenue by fiscal year from `pocore_foundation__gift` joined to `pocore_foundation__date`, and compare it to
`pocore__year.revenue` (they differ: `pocore__year` is individuals only and eligible gifts only, which is why).

---

### Session 4: groups and test-size statistics (90 min)

**Goal:** be able to explain every column on `pocore__group` and `pocore__group__test_option`, and judge the statistics.

**Read, in order**
1. `macros/engine_config/pocore_engine_config__standard_groups.sql`, `macros/client_config/pocore_client_config__all_groups.sql`.
2. `models/5__modules/required/group/pocore_group__membership__month.sql` (validation of ids, population filter, `union all` per group).
3. `pocore_group__baselines__month.sql` (per group × KPI × window × anchor: rate, variance p(1-p), revenue gap).
4. `pocore_group__power.sql`: pooled / recent / same-season baselines, `mde_abs = (z_{1-α/2} + z_power) * sqrt(var * (1/n_t + 1/n_h))`, `is_unstable`, `is_testable`. Then `macros/helpers/pocore_helpers__z.sql`.
5. Certified: `certified/pocore__group.sql` → `macros/sql/pocore_sql__group_summary.sql`, `pocore__group__test_option.sql`, `pocore__group__month.sql`, `pocore__person__group.sql`, `pocore__person__group__term.sql`; also `pocore_group__flows__month.sql`.
6. `integration_tests/explore/05_groups.sql`, `06_baselines.sql`, `07_power.sql` (skip `09_splits_and_sets.sql`: it's stale, see sharp edge 15).

**What to look for**
- The population filter (individuals, not deceased) is added to *every* group, standard and custom.
- `is_window_complete` drives everything: baselines pool only complete anchors.
- Same-season = complete anchors 11-13 months before as_of. For the 365-day window those anchors can't be complete yet, so `planning_basis` falls back to `recent`. Work out why.
- `value_per_point = people × 0.01 × revenue_gap_recent`. `revenue_gap` is observational (givers' capped revenue minus non-givers'), not causal. Decide if the wording on the page is honest about that.
- `gave_count_Nd` on `pocore__group__month` is rebuilt as `round(rate × n)`. Check that this is exact.

**Self-check**
1. At 2026-09-30, there are two prospects (D07, D08) but `std_prospect_v1` has 1 person. Why?
2. Why does a brand new custom group still get a row in `pocore__group`?
3. Why is `value_of_detectable_lift` not a ranking of where the money is?
4. What does `is_testable = false` mean in plain words?
5. Which holdout does `pocore__group` use, and which does the report's "Try a different group" use?

<details><summary>Answers</summary>

1. D08 is an organisation; the population filter keeps individuals only. (Likewise D09 is deceased, so `std_deep_lapsed_v1` has 1, not 2.)
2. `pocore_group__power` builds `eligible` from every series and cross joins the lookbacks, so a group with no complete history still gets its size, with null rates.
3. It shrinks as tests get more sensitive (a bigger group has a smaller detectable lift). It is a floor for test planning. `value_per_point` is the headline.
4. The smallest lift a test could prove is more than `max_plausible_relative_lift` (default +50% relative) of the planning baseline, so the test would almost certainly come back inconclusive.
5. `pocore__group`: `module__group.summary_holdout_pct` (default 15). The report: `module__insights.holdout_pct`, recomputed in the browser (sharp edge 10).
</details>

**Exercise.** Predict who is in `std_lapsed_v1` at 2026-09-30 (answer: D01, D04, D06, D10). Check with
`select * from {{ ref('pocore__person__group') }} where group_id = 'std_lapsed_v1'`. Then by hand, take
p = 0.10, n = 10,000, holdout 15%, α 0.05, power 0.8 (z total = 1.959964 + 0.841621 = 2.801585) and compute the detectable lift.
(≈ 2.8016 × sqrt(0.09 × (1/8500 + 1/1500)) ≈ 0.0235, i.e. 10% → 12.35%.) Find the same formula in `pocore_group__power` and in the
`detectableLift` function in `template.html`.

---

### Session 5: movement (the `pocore__year` waterfall) (60 min)

**Goal:** be able to rebuild the Scoreboard by hand.

**Read, in order**
1. `models/5__modules/optional/movement/pocore_movement__person__year.sql` (status rules, same-period columns).
2. `certified/pocore__year.sql` (status counts, retained / lost, dollar bridge, `is_partial_year`, `has_full_history`, lags).
3. `certified/pocore__cohort__year.sql` (incl. `first_one_time`) and `certified/pocore__person__year.sql`.
4. `macros/helpers/pocore_helpers__fiscal_year.sql`.
5. `integration_tests/tests/assert_donor_movement.sql`, `assert_dollar_bridge.sql`, `assert_year_same_period.sql`; then the RECIPES.md "Scoreboard" section.

**What to look for**
- The identity: `revenue = last_year_revenue + upgrade − downgrade − lost + new + reactivated`. Convince yourself it must hold (retained this year = retained last year + upgrade − downgrade; last year = retained last year + lost).
- Statuses: New = first gift ever **or** a 5+ year gap; Reactivated = 2-4 year gap. This is a *different* reactivation from `is_reactivation_gift` (sharp edge 5).
- Movement includes deceased individuals but excludes organisations. Groups exclude both.
- Same-period: as_of moved into each fiscal year. `lost_donors` in a partial year means "not yet this year".

**Self-check**
1. D06 gave $60 and was refunded. Is D06 a 2025 donor? With what revenue?
2. In 2026 (partial) `lost_donors` = 4. Why should the page say "not yet" rather than "lost"?
3. When is `has_full_history` false, and why does it matter for "New"?
4. If as_of = 2026-12-31 (calendar FY), is 2026 `is_partial_year`?

<details><summary>Answers</summary>

1. Yes, as a `New` donor with `amount_given` = 0. The year has a real (non-refund) gift, so it counts (sharp edge 7).
2. Those donors gave in 2025 and simply haven't given *yet* in 2026. The year isn't over.
3. When the year is fewer than 5 years after the first year of data. Early years over-count "New", because a returning donor with no visible history looks new.
4. Yes. `is_partial_year` is `fiscal_year = FY(as_of)` even when as_of is the last day of the year (sharp edge 9).
</details>

**Exercise.** From `raw_gifts.csv`, fill in the 2025 row by hand: total donors, new, second year, lost, revenue, and every
bridge term. Then check `select * from {{ ref('pocore__year') }} where fiscal_year = 2025`. (Expect 4 donors: 3 new (D04, D06, D10)
and 1 second year (D03); 1 lost (D01); revenue 440 = 175 + 50 − 0 − 75 + 290 + 0.)

---

### Session 6: cohorts (first gift, monthly, payback) (75 min)

**Goal:** understand the two cohort types, the 95th-percentile cap, cost allocation and "finished only".

**Read, in order**
1. `models/5__modules/optional/cohort/pocore_cohort__person__first_gift_age.sql` (windows `[first_gift_date, +N months)`, `is_observed`).
2. `pocore_cohort__first_gift__age.sql` (the cap, nearest rank, `value_index`) and `macros/sql/pocore_sql__cohort_age.sql`.
3. `pocore_cohort__person__sustainer_age.sql` → `pocore_cohort__sustainer__age.sql` → `certified/pocore__cohort_month__age.sql` (the wedge).
4. `pocore_cohort__person__acquisition_cost.sql` (spend ÷ new donors per channel × fiscal year; the client's own cost wins) and `certified/pocore__channel__payback.sql`.
5. `certified/pocore__cohort__age.sql`, `pocore__cohort__age__breakdown.sql`.
6. Tests: `assert_first_gift_cohort_age.sql`, `assert_cohort_month_age.sql`, `assert_spend_allocation.sql`, `assert_channel_payback.sql`.

**What to look for**
- `cohort_type` is a mandatory filter: a monthly donor is in both `first_gift` and `first_recurring`.
- `age_months` means different things. For `first_recurring` it is calendar months of life (1 = the start month). For `first_gift` it is the end of a window of N months since the first gift.
- Two caps that must not be confused: `revenue_cap` (fixed dollars, set before a test) on outcomes and experiments, and the cohort cap (95th percentile per cohort-year × age).
- Spend for a channel-year with no new donors isn't allocated. Spend channel names must match `people.acquisition_channel` exactly.
- Breakdowns use raw `acquisition_channel`, not `acquisition_channel_band` (sharp edge 13).

**Self-check**
1. The 2025 first-gift cohort: who is in it, and is age 24 observed at as_of 2026-09-30?
2. D05's allocated cost is $500 but `acquisition_cost` is $30. Why?
3. The $100 Event spend in 2022 goes where?
4. Why does `pocore__channel__payback` show null instead of a partial number?

<details><summary>Answers</summary>

1. D04, D06 and D10 (D06's first gift counts; the refund is a separate row). Age 12 is observed for all three. Age 24 is not (`people_observed` = 0, values null). Value at 12 = (40 + 0 + 250) / 3 ≈ 96.67.
2. The client gave a per-person `acquisition_cost` (people extra column), and it wins over allocation.
3. Nowhere: no Event donor was recruited in 2022, so it is unallocated (by design, tested in `assert_spend_allocation`).
4. "Finished numbers only": a value must cover every donor in the row. Otherwise the report shows "not yet".
</details>

**Exercise.** Predict `pocore__channel__payback` for Web 2025 (2 donors; spend 200 + 100 = 300 → $150 each; raised by month 3 =
(40 + 0) / 2 = $20; never paid back so far). Check with `select * from {{ ref('pocore__channel__payback') }}`. Then notice the
value 96.66666412 in `pocore__cohort__age`: why isn't it 96.666667? (Sharp edge 12.)

---

### Session 7: experiments (60 min)

**Goal:** be able to read a test result and judge the statistics and checks.

**Read, in order**
1. DESIGN_v0.2.0.md §9.6 and the v0.18.0 / v0.19.0 notes (v0.19 renamed contacted/held back to test/control).
2. `models/1__input/pocore_input__experiment_assignment.sql`, `macros/client_config/pocore_client_config__experiment_tests.sql`.
3. `models/5__modules/optional/experiment/pocore_experiment__person.sql` (outcome anchored on `assigned_date`, `gave_before`).
4. `certified/pocore__experiment.sql` (pooled SE, `result`, `extra_revenue`, `is_split_as_intended`, `is_balanced`).
5. `integration_tests/tests/assert_experiment_readout.sql` (hand-worked numbers in the header) and the demo's `po-nonprofit-analytics/models/conform/conform_test_assignments.sql` (the faked lift).

**What to look for**
- The engine never draws a split. Assignment is an input (D9: real-world events come in as inputs).
- The outcome definitions are the same as the lookahead's, anchored on the list date.
- `is_finished` needs the *last* list date + window ≤ as_of, and people on both sides.
- Interval: `rate_difference ± z × sqrt(p_pooled(1−p_pooled)(1/n_t + 1/n_c))`. A pooled SE is the usual choice for a test of no difference. For an interval it is less standard (sharp edge 8).
- The balance check is itself a significance test on `gave_before`.

**Self-check**
1. `ye_2024`: rates 0.5 vs 0.0. Why "no_difference"?
2. D06 gave $60 within 30 days of `spring_2025` and was refunded. Outcome? Revenue?
3. `monthly_2026` has 1 person per side for an intended 20% control. Which checks fail?
4. What happens to assignments for `not_configured`?

<details><summary>Answers</summary>

1. Two people a side: margin 0.8487, so the range −0.349 to 1.349 includes 0.
2. Outcome 1 (gave counts the gift); revenue 0 (net, floored at 0).
3. `is_split_as_intended` (50% vs 20%) fails, so `is_trustworthy` is false. `is_balanced` passes (tiny n). The result is `not_finished`.
4. They are dropped (inner join to configured tests).
</details>

**Exercise.** Recompute `ye_2024`'s `difference_low` / `difference_high` with a calculator from the test header, then
`select * from {{ ref('pocore__experiment') }}`. Then read the demo's `conform_test_assignments` and say in one sentence
why its `lapsed_letter_2025` "lift" passes `is_balanced` (the nudge moves people based on giving *after* the list, and
`gave_before` looks only *before* it).

---

### Session 8: insights exports and the report (75 min)

**Goal:** trace any number on the page to a table, a filter and arithmetic, and know which maths the browser does.

**Read, in order**
1. `pocore-insights/README.md`, then `RECIPES.md` (every number's recipe).
2. Engine: `macros/client_config/pocore_client_config__insights_settings.sql`; `models/5__modules/optional/insights/pocore_export__insights_settings.sql`, `__dimensions.sql`, `__measures.sql`, `__cube.sql`, `__group_boxes.sql`; `tests/pocore_group_boxes_match.sql`, `tests/pocore_dimension_cardinality.sql`.
3. Report: `src/pocore_insights/cli.py` → `data.py` (`read_table` via `dbt show`, `_check_engine`, `_read_optional`, `load`) → `guard.py` (privacy stop) → `build.py` (inlining) → `template.html` (`detectableLift`, `renderBuild`, `renderBridge`, `renderCost`, `renderResults`).
4. Compare `pocore-insights/src/pocore_insights/__init__.py` (`ENGINE_MIN`/`ENGINE_BELOW`) with `macros/engine_config/pocore_engine_config__version.sql`.

**What to look for**
- The report holds no credentials: dbt does the connecting, one `dbt show` per table.
- What the browser computes (sharp edge 10): cube re-sums, rates, revenue gap, value per point, detectable lift and `testable` (`lift / planning <= 0.5`), payback year `ceil(months / 12)`, survival %.
- Privacy: `guard.py` stops if more than 10% of people sit in cube cells below `min_group_size`. Small groups are hidden on screen, but they are still in the file.
- "Start from" boxes are checked by `pocore_group_boxes_match` (people now = the cube's count for those boxes).

**Self-check**
1. The report shows "Giving this year". Which table, filter and column?
2. A client sets `max_plausible_relative_lift: 0.3`. Does "Big enough to test" in "Try a different group" follow?
3. The client switches `cohort` off. What happens in the report?
4. Why is the cube's `recent` period "the last 3 complete month-ends"? Where else is "3" defined?

<details><summary>Answers</summary>

1. `pocore__year`, `fiscal_year = <picked>`, `revenue`.
2. No. The browser hard-codes 0.5, while `pocore__group.is_testable` follows the setting.
3. `_read_optional` returns None and those cards and tabs are left out. Note that it also swallows real errors (sharp edge 11).
4. Hard-coded in `pocore_export__insights_cube`. The engine's equivalent is `module__group.baseline_recent_anchors` (default 3), so the two drift if a client changes it.
</details>

**Exercise.** Pick three numbers in `pocore-insights/out/Supporter Insights - 2026-10.html` (one Scoreboard bar, one Acquire
cost, one test-planning lift). For each, write the RECIPES.md recipe and the certified SQL behind it, and say whether the
browser does any arithmetic. Then run `uv run --project .. dbt show --profiles-dir . --inline "select * from {{ ref('pocore_export__insights_settings') }}"`
in integration_tests and find `test_z` (2.801585).

---

### Session 9: testing and release workflow (60 min)

**Goal:** know what is tested, what is not, and how a version reaches the demo and the report.

**Read, in order**
1. SPEC.md D9-D12 (idempotence, warehouses and the trap list, z lookup, versioning) and DESIGN_v0.2.0.md §10-§11.
2. `tests/generic/*.sql` (contract-level: refund sign, recurring has schedule, suspected unlinked recurring, exclusion reason, unique combination) and the singular `tests/pocore_*.sql`.
3. `integration_tests/tests/`: skim the headers of `assert_rollups.sql`, `assert_kpi_outcomes.sql`, `assert_group_baselines.sql`, `assert_star_shape.sql`, `assert_certified_consistency.sql`, `assert_reconciliation_and_health.sql`.
4. `models/9__admin/pocore_admin__health.sql`, `pocore_admin__reconciliation.sql`.
5. Release mechanics: `dbt_project.yml` `version` + `pocore_engine_config__version` + git tag `vX.Y.Z-prototype`; the demo pins it in `po-nonprofit-analytics/packages.yml`; the report checks it in `__init__.py`. The demo runs via `run.sh` (sets `PO_AS_OF` to the last month-end).

**What to look for**
- Integration tests are hand-calculated, "zero rows = pass" singular tests. Check that the header arithmetic is actually independent of the SQL under test.
- Gaps the fixtures admit: no downgrades or reactivations (`assert_dollar_bridge` says so), no gifts after as_of (G016 is a pledge the conform drops), one sustainer.
- DuckDB passing is not proof (D10). Each change must also be built on BigQuery (the demo, `--target dev`).
- Health vs tests: tests stop the build; `pocore_admin__health` lists things that are allowed but need a human look.

**Self-check**
1. Which three places hold the engine version, and which one does the report read?
2. Why can't the integration tests gate on the experiment module the way they do on movement?
3. Name two behaviours no fixture covers.

<details><summary>Answers</summary>

1. `dbt_project.yml` `version`, `pocore_engine_config__version()`, and the git tag (plus the unrelated `pyproject.toml` 0.3.5). The report reads `engine_version` from `pocore_export__insights_settings` (the macro).
2. From the client project, `var('experiment_assignments_model')` is not visible (it is under `po_core:`), so `module_enabled('experiment')` always returns false there (sharp edge 1). The experiment test is left ungated instead.
3. Any two of: downgrades or reactivations in `pocore__year`; gifts dated after as_of; band labels with apostrophes on BigQuery; a non-calendar fiscal year in the fixture (the integration project uses the default, 1).
</details>

**Exercise.** Write a new hand-calculated test on paper (don't commit): "D03 is `active` at 2026-09-30 with `gift_count_12m` = 1,
`net_giving_12m` = 150", in the style of `assert_lifecycle_stages_2026_09_30.sql`. Then list what you'd need to add to the seeds to
cover a downgrade in `pocore__year` (e.g. D03 gives less in 2026 than in 2025, before as_of).

---

## 3. Key concepts glossary

| Term | Meaning | Where |
|---|---|---|
| **as_of** | The run's cutoff date (var `as_of`, usually `PO_AS_OF`). No `current_date()` anywhere. Gifts after it are excluded from lookback, movement, cohorts. A window is complete only if it ends by then. | `pocore_client_config__as_of_date` |
| **Month-end anchor** | Each snapshot date (the last `snapshot_lookback_months` month-ends ≤ as_of). Called `snapshot_date` in the rollup, `month_end_date` in foundation, `anchor_date` in outcomes and baselines. Lookback ≤ anchor, lookahead > anchor. | `pocore_rollup__person__month_end_lookback` / `_lookahead` |
| **KPI-eligible** | The gift counts toward giving behaviour (conform decides; engine default `cash`, `pledge_payment`, `daf`). Ineligible gifts stay in with `exclusion_reason` and count only in reconciliation and totals. | `pocore_engine_config__default_kpi_eligible`, conform |
| **Qualifying gift** | Counts as "gave": eligible, not a refund, and one-time **or** the first payment of a recurring schedule. Routine monthly payments don't qualify. | `pocore_event__gift.is_qualifying` |
| **Lifecycle stage** | One per person per month-end, first match wins: sustainer (recurring payment ≤ `recurring_active_days`), new (first gift ≤ 90 days), active (≤ 365), lapsed (366-730), deep_lapsed, prospect. | lookback rollup, `pocore_engine_config__lifecycle_stages` |
| **Reactivation** | Two meanings. `is_reactivation_gift`: a gift more than 365 days after the previous one. Movement `Reactivated`: a gap of 2-4 fiscal years. | event gift; `pocore_movement__person__year` |
| **Capped revenue** | `revenue_Nd` = window revenue floored at 0 and capped at `revenue_cap` (default $1,000, fixed dollars, for outcomes, baselines, experiments). Not the same as the **cohort cap**: the 95th percentile of value per cohort-year × age (`capped_value_to_date`). | lookahead; `pocore_cohort__first_gift__age` |
| **Finished vs not yet** | A number only shows when it covers everyone it describes: `is_complete_Nd` (outcome windows), `is_observed` / `people_observed < people_started` (cohorts), `is_finished` (experiments), `is_partial_year` (movement), null `raised_per_donor_*` (payback). The report prints "not yet". | throughout |
| **has_full_history** | The year or cohort is 5+ years after the first year of data, so "New" and "Reactivated" are trustworthy. | `pocore__year`, cohort tables |
| **Bands** | Labelled buckets defined once on a column: `{label, values}` or `{label, min, max}` (min inclusive, max exclusive), giving `<col>_band`. Engine-owned: `first_gift_band`, `lifetime_giving_band`. Client: `acquisition_channel_bands`, `people_extra_columns[].bands`. Missing → "Not recorded" / "No gift yet". | `pocore_engine_config__bands`, `pocore_helpers__bands` |
| **Boxes** | On a group: the report checkboxes `{dimension: [values]}` that make up the group exactly. Feeds "Start from"; tested by `pocore_group_boxes_match`. | standard groups, client groups |
| **Test / control** | The two sides of a client's test (v0.19.0). The control is whatever would normally happen. Config `control_pct`. Never called "groups" (a group is a rule-defined population). | `pocore__experiment` |
| **Group** | A named, versioned rule (`*_vN`, custom ids `cust_`) over the lookback columns, re-checked at every month-end. Population filter: individuals, not deceased. One rule, no splits (v0.14.0). | `pocore_group__membership__month` |
| **Cohort** | People who started together (first gift, first recurring payment); membership never changes, measured by age. Groups slide; cohorts are anchored. | cohort module |
| **Schemas** | `pocore_foundation`: tested facts for analysts. `pocore`: certified tables + exports + admin (where BI connects). `pocore_internal`: inputs, rollups, module workings (visible, unsupported, may change). | `dbt_project.yml` `models:` block |
| **Certified** | A module's public outputs in `certified/` folders: built only from foundation (or statistics from it), "One row per ..." + a uniqueness test. Exports (`pocore_export__*`) are not certified: report configuration and the cube only. | DESIGN §5.3, §5.5 |
| **Module enable rules** | `group` is required (no switch). `movement`, `cohort`, `insights`, `experiment` are optional, on by default, off with `module__<name>: {enabled: false}`. Experiment is also off without `experiment_assignments_model`; payback also needs a cost source. `enabled` is the gate; tags are labels only. Nothing outside a module may `ref()` into it. | `pocore_client_config__module_enabled` |
| **3-grain rule** | A certified table has at most three grain levels: one primary, an optional time, an optional split or setting (e.g. `pocore__cohort__age__breakdown` = cohort × age × breakdown). Need a fourth? Split the table by kind. | DESIGN §5.3 rule 10 |
| **Conform** | Client models that reshape sources into the contract (`people`, `gifts`, optional `spend`, `test assignments`). All meaning and cleanup; identity resolution too. | client `models/conform/` |

---

## 4. Where to look when...

| Situation | Look here first | Then |
|---|---|---|
| **A number looks wrong on the page** | RECIPES.md: find the table + filter + formula. Query that certified table directly. If the table is right, the bug is in `template.html` (browser arithmetic) or `data.py` (which columns are kept). | If the table is wrong: the module's internal model (e.g. `pocore_movement__person__year`), then foundation (`pocore_foundation__gift` / `__person__month_end`), then **conform** (VISION: "when a number looks wrong, look here first"). `pocore_admin__reconciliation` ties gift totals to the input; `pocore_admin__health` flags patchy loads and unlinked recurring. |
| **A client wants a new column** | A client attribute: `people_extra_columns` (`- name: x`, optional bands) in their `vars: po_core:`. It flows through `pocore_input__people_attr` → `pocore_entity__person` → foundation and group rules. To show it in the report, add it to `module__insights.dimensions` too. A gift-derived person column: `rollups` (→ `rollup_*`). | A new *engine* column for everyone: compute it in the lookback rollup (or entity), add it to `macros/columns/`, document it in the yml, add an integration assertion, MINOR bump. Gift attributes: `gifts_extra_columns` (plain strings, unlike people). |
| **A new group** | Client `module__group.groups`: `id: cust_..._vN`, `label`, `rule` (SQL over lookback + person columns), optional `primary_kpi`, `primary_window_days`, `boxes`. Check `pocore__group` and `pocore__person__group`. | A standard group for everyone: `pocore_engine_config__standard_groups` (MAJOR if you change an existing rule: new `_vN` id). Validation: `pocore_group__membership__month`, `pocore_client_config__all_groups`, `pocore_sql__group_summary`. |
| **A new optional input** | Follow `spend` (v0.13.0) or `experiment_assignments` (v0.18.0): a `*_model` var defaulting to null in `dbt_project.yml`, a `models/1__input/pocore_input__<x>.sql` with `config(enabled=...)` **and** the placeholder `if/else` (disabled models are still parsed), and a decision record (DESIGN rule 15). | Read it in an entity/event (or foundation `pocore_foundation__spend`-style) model, never straight from a module (sharp edge 8). Add an input to the integration fixture's seeds + conform, and a hand-calculated test. Update README "Optional inputs". |
| **The build fails with a `po_core:` error** | Search for the message text in `macros/client_config/` (almost all validation lives there) and in model headers (`pocore_group__membership__month`, `pocore_sql__group_summary`, the lookahead rollup, cohort models). The message names the setting to fix. | A contract failure (not_null, accepted_values, refund sign, recurring has schedule) is in `models/1__input/_pocore_input.yml` + `tests/generic/`: fix the **conform**, not the engine. "Column not found" in a group rule usually means the rule names an outcome column (blocked on purpose) or an `attr_` that isn't in `people_extra_columns`. |

---

## 5. Known sharp edges worth reviewing critically

Ordered roughly by how much they could hurt. Each was found in the code or docs as of v0.19.0. "Verify" means I
reasoned it from the code but did not run it on a real warehouse.

1. **Vars under `po_core:` are invisible from client `config()` blocks.** `pocore_client_config__module_enabled` reads `var('module__<x>')`, but a client project's nodes can't see the package's namespaced vars. Called from a client, it returns the defaults: movement, cohort and insights are always on, and experiment is always off. The macro header admits this. The integration tests gate on it, so a client who turns `cohort` off and copies those tests would get enabled tests that `ref()` disabled models. Consider: should the switch live at the top level of `vars`, or should client tests not gate at all?
2. **Disabled models are still parsed.** That is why `pocore_input__spend` and `pocore_input__experiment_assignment` wrap their SQL in `{% if %}` with a `select 1 as placeholder`. The rule "nothing outside a module may ref() into it" is convention only. Nothing enforces it except a failing parse when someone switches a module off. `pocore__channel__payback` has an extra enable condition (`has_cost`). Worth a CI job that builds with every optional module off.
3. **Gifts after as_of are not cut in the event or foundation layer.** `pocore_event__gift` and `pocore_foundation__gift` keep every gift, and `pocore_rollup__person__month_end_lookahead` joins gifts after the anchor with no `<= as_of` bound. Incomplete windows are flagged `is_complete_Nd = false` and left out of baselines, but the foundation values for recent anchors (and `next_gave_date`) can contain gifts after as_of. That matters for backtests (re-running a past `PO_AS_OF`) and for the demo, where a plain `dbt build` without `run.sh` uses the `2026-10-31` fallback while the synthetic data runs to the current month. Movement, cohorts and experiments do filter on as_of. The fixture has no post-as_of gift, so nothing tests this. Verify, and decide whether to bound the lookahead at as_of.
4. **"YTD" and "prior year" are calendar, not fiscal.** `net_giving_ytd`, `net_giving_prior_year`, `gave_prior_year_not_ytd` and the rollup `ytd` window use `extract(year ...)`, while movement uses `pocore_helpers__fiscal_year`. For a July fiscal-year client, the snapshot "YTD" won't match the Scoreboard. `net_giving_ytd` has no yml description saying so.
5. **The same words mean different things.** "Reactivated" is a 365+ day gap on gifts and groups (`is_reactivation_gift`, `cust_won_back_*`) but a 2-4 fiscal-year gap in movement. "New" means a first gift within 90 days for the stage, but first gift ever *or* a 5+ year gap in movement. `age_months` differs between cohort types. Each is defensible, but the report shows several of them side by side.
6. **`recurring_active_days` is a client var but drives `lifecycle_stage`.** SPEC D6 says the stage thresholds are fixed and not overridable, yet changing this var changes who is a "sustainer" (and the `std_sustainer_v1` group and `retained_*`) for that client. The demo's `conform_gifts` also hard-codes 45 days for its derived schedule breaks, coupling conform to an engine var.
7. **Refunds and donor counts.** A fully refunded donor counts as a donor that year with $0 (D06 is "New" in 2025), and is "lapsed" rather than "prospect". A refund dated after an outcome window leaves "gave" at 1 (D4, an accepted consequence). Confirm these are the definitions you want to defend to a client.
8. **The experiment module reads input directly.** `pocore_experiment__person` refs `pocore_input__experiment_assignment`, which breaks the v0.4.0 rule that only entity, event and admin read input (modules read foundation). Also worth judging on the statistics side: the interval uses a pooled SE (fine for a test of no difference; an unpooled SE is more usual for an interval), the balance check is a significance test (with many tests, about 1 in 20 fair splits will "fail"), and unlike groups the experiment population isn't filtered to individuals who are not deceased.
9. **`is_partial_year` when as_of is the fiscal year-end.** It is `fiscal_year = FY(as_of)`, so a run on 2026-12-31 (calendar FY) still marks 2026 partial and the report says "not yet" for a finished year.
10. **The report recomputes some maths in the browser.** DESIGN rule 18 allows one exception (the test size in "Try a different group"), but `renderBuild` also recomputes rates, the revenue gap and value per point from the cube, and hard-codes the testable threshold at `0.5` (the engine's `max_plausible_relative_lift` is a client setting). The cube's `recent` = 3 months is hard-coded where the engine has `baseline_recent_anchors`. `data.py` hard-codes `summary_holdout: 0.15` (it looks unused). The copied group-rule snippet's `quote()` strips apostrophes from values, so a value like `Children's` gives a rule that matches nobody. Each one is a drift risk.
11. **`_read_optional` swallows every read error.** A dropped connection or a renamed column on an optional table silently removes a tab instead of failing the build. Consider failing unless the module is known to be off (the settings export could list which modules are on).
12. **Warehouse portability.** Band SQL in `pocore_client_config__insights_settings` escapes apostrophes by doubling them (`''`), which is exactly SPEC D10 trap 7 for BigQuery, and that SQL runs in the cube. Column names like `month` (spend), `period`, `value`, `setting` are fine on DuckDB/BigQuery, but check them against Snowflake, Databricks and SQL Server reserved-word lists before claiming portability (the docs already avoid a bare `group`). `dbt.type_float()` is a 4-byte REAL on DuckDB (hence 96.66666412 in the cohort tables). It is harmless for display but could make exact-equality tests flaky. Verify each on the target warehouses.
13. **Channel definitions.** Cohort breakdowns and payback use raw `acquisition_channel` (`'unknown'` when empty), not `acquisition_channel_band`, while the report's checkboxes use bands and "Not recorded". Spend allocation needs spend channel names to match people's values exactly. VISION wants a failing check for unmatched spend channels; it isn't built (unmatched spend is just unallocated).
14. **Synthetic data is not deterministic between builds.** The `gen__*` models use `rand()` / `generate_uuid()` and roll forward with `current_date()`. Every rebuild changes person ids and numbers. `conform_test_assignments`' hash split is repeatable only within one generated dataset, and figures quoted in DESIGN (e.g. "395 vs 394") won't reproduce. Never use the demo to compare two engine versions unless both read the same generated tables.
15. **Docs drift.** SPEC.md still uses the old `pode_` names and layers in places. DESIGN's v0.18.0 text says contacted/held back. The `pocore_foundation__person` header mentions the removed `_span` tables. `integration_tests/explore/09_splits_and_sets.sql` describes `split_by` / group sets (removed in v0.14.0), and the explore files cite old `models/ftr/` paths. SPEC D12 promises a `CHANGELOG.md` with "numbers that will change", but there is none: DESIGN's version notes serve instead. The version lives in two engine places plus the tag (and `pyproject.toml` says 0.3.5).
16. **Small inconsistencies.** `pocore_admin__health`'s `modules_on` list omits `experiment`. `gifts_extra_columns` takes plain strings while `people_extra_columns` takes `- name:`. The exports `pocore_export__insights_tenure`, `__next_gift` and `__month` are still built, but report 0.15 doesn't read them (DESIGN rule 14, "build only what's used"). `gave_count_Nd` on `pocore__group__month` is `round(rate × n)` rather than a count.

**Suggested way to use this list:** after each session, pick the sharp edges that touch what you just read and decide
for each one: fix, document, or accept. Record the decision in DESIGN so it doesn't come back.
