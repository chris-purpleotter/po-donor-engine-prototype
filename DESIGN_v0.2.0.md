# v0.2.0 / v0.3.0 design: `po_core`, foundation and certified

**Status:** draft for review (rewritten 2026-11-18). Nothing here is built yet. Once it is accepted, it replaces the matching parts of `SPEC.md`: §3 (serving outputs), D13 (naming), and the layer table.

**How to read this:**
- §1–§2: the idea and the structure.
- §3–§5: the rules.
- §6: what v0.2.0 actually builds.
- §7–§8: how clients and the internal layers work.
- §9: the future direction (designed, **not** built).
- §10–§13: work list, risks, use-case gaps, open decisions.

---

## 1. The idea

**Contract in, contract out.** The client supplies standard inputs (`people`, `gifts`). The engine returns two kinds of reliable output:

| tier | reliable? | for | character |
|---|---|---|---|
| **Foundation** | yes: tested, grain-specific, maintained by us | advanced analysts | **flexible.** The facts and standard definitions, ready for any further modelling (Kimball or otherwise). |
| **Certified** | yes: built **only from foundation** | business users, dashboards | **opinionated.** Our view of what to look at: segments, baselines, test planning, movement, cohorts. |
| **Internal** | — | us | the machinery: Jinja, statistics, advanced patterns. Clients don't touch it. |

**The iterative dynamic.** Certified is our *opinion*. A client who disagrees, or needs something else, builds on foundation in their own project. If their version turns out to be a better opinion, we add it to certified or replace ours. This works because every opinion, ours and theirs, starts from the same tested facts.

**Foundation is not opinion-free.** Stage thresholds, eligible gifts and reactivation are *definitional* opinions. So foundation always exposes **the ingredients next to each derived value** (`days_since_last_gift`, `gift_count_12m`… next to `lifecycle_stage`), and the **forward outcomes** that baselines are built from. Anyone can rebuild our opinions from the same rows.

**Guiding principle for certified:** the engine absorbs the complexity so the output doesn't have to. A certified table is about one thing, optionally over time, optionally split one way, and its name says so.

---

## 2. Names, tiers and schemas

**Package:** `po_core`. **Prefix:** `pocore_`. The prefix is longer than `poc_`, which reads as "proof of concept", and more distinctive than `core_`, which would risk colliding with clients' own models. The clean release repo becomes `po-core`.

| tier | name pattern | folder | schema |
|---|---|---|---|
| canonical (internal) | `pocore_can__*` | `can/` | `pocore_internal` |
| features (internal) | `pocore_ftr__*` | `ftr/` | `pocore_internal` |
| segments (internal) | `pocore_seg__*` | `seg/` | `pocore_internal` |
| metrics (internal) | `pocore_mtr__*` | `mtr/` | `pocore_internal` |
| **foundation** | `pocore_foundation__<grain>` | `foundation/` | `pocore_foundation` |
| **certified** | `pocore__<grain>` | `certified/` | `pocore` |
| **admin** | `pocore_admin__*` | `admin/` | `pocore` |

```
inputs → can → ftr → seg ──→ FOUNDATION ──→ CERTIFIED
                      │          ▲              ▲
                      └→ mtr ────┼──────────────┘   (statistics: built from foundation,
                                 │                   feed certified)
                         (internal machinery)
```

Concretely:
- **Foundation** is assembled from the internal fact-building layers (`can`, `ftr`, `seg`).
- **The statistics layer (`mtr`)** reads *foundation*, not the raw internals, so every certified number traces back to foundation rows.
- **Certified** reads foundation and `mtr` only.

- **A name with no layer code is certified**: the shortest names go to the tables most people read.
- **Public tiers use words, internal tiers use 3-letter codes.**
- **No dbt aliases:** model name = warehouse table name = BI name.
- **A business-user BI connection needs only `pocore`.** Advanced analysts also get `pocore_foundation`.
- **Internals are visible but unsupported.** Referencing them is "at your own risk", and they may change in any release. Convention first; enforce with dbt `access: private` only if clients start depending on internals. *(Verify how dbt `access` behaves across packages before relying on it.)*

---

## 3. Contract in

### 3.1 Renames
| today | v0.2.0 |
|---|---|
| input `donors` | `people` |
| `donor_id` | `person_id` |
| `donor_type` (`individual` / `organization`) | `person_type` (same values) |
| var `donors_model` | `people_model` |
| var `donors_extra_columns` | `people_extra_columns` |

**Why `person`:** the contract already includes people with zero gifts (prospects), and non-donor sources will grow that group. "Donor" becomes a state (a stage or flag), not the entity. Organisations remain `person_type = 'organization'`.

### 3.2 Three scope statements
1. **Who a person is:** anyone the organisation knows, with or without gifts. `person_id` is whatever unit the conform produces (an individual, or a household). D2 still applies: randomisation never splits the unit.
2. **What a gift is:** one row per gift or refund. **No soft credits.** Every gift is credited to exactly one person, or "every gift counted once" breaks. Gift splits across funds stay out of `gifts`.
3. **What one run covers:** one reporting entity. **`org_unit`** is reserved as an optional **partition key**: it leads every table's key when present and does not count as a grain level.

### 3.3 The contract drives what gets built (modules)

The client never picks modules. They deliver contract inputs, and the engine builds whatever those inputs support. A client with only `people` and `gifts` gets a complete, working set of outputs. Each additional input unlocks more.

| contract level | example | what it switches |
|---|---|---|
| required inputs | `people`, `gifts` | the core: always on; the build fails without them |
| optional inputs | `recurring_schedules`, `finance_totals`, future `activities`, experiment inputs | **whole modules**: their tables exist only when the input is configured (`*_model` var set) |
| optional columns on an input | `acquisition_cost` on `people`, future `cancel_reason` on `recurring_schedules` | **columns**: filled when supplied, NULL otherwise |

**The contract documents what each optional input unlocks**, so it doubles as the phasing menu ("supply this, get that"). Example:

| optional input / column | unlocks |
|---|---|
| `recurring_schedules` | accurate recurring status (replaces the heuristic), sustainer KPIs; future `foundation__recurring_plan` and plan-based lapse features |
| `finance_totals` | finance reconciliation checks |
| `people.acquisition_cost` | CPA and LTV:CPA columns |
| future `activities` | activity features, contact health checks (were holdout people contacted?) |

**Mechanics:**
- **`enabled` is the gate, not tags.** Module models start with `config(enabled = pocore_client_config__module_enabled('<module>'))`. A disabled model doesn't exist in the project, and dbt refuses at compile time if an enabled model depends on it. The client runs a plain `dbt build`. Tags (`tag:pocore_<module>`) are labels for selection, docs and BI, never the gate: a tag-excluded model still exists, and anything referencing it fails at run time.
- **`pocore_client_config__module_enabled()` reads the contract:** a module is on when its input var is configured. This extends today's `modules:` var and `pode_module_enabled()`.
- **Opinion modules** are the only explicit switches: modules that need no new data but may not be relevant (e.g. `cohort`, formerly `sustainers: false` for a client without a monthly-giving programme). They default to on when the data supports them.
- **Tables disappear, columns don't.** When a module is off, its whole tables are disabled, but its columns on shared tables stay as NULL (rule 6). Dashboards and custom models never break when a module is turned on or off.
- **Configured ≠ good.** Supplying an input switches its module on. Health checks report fill rates per input and column, so a thin input is visible rather than silently producing weak numbers. Contract tests stay the hard gate.

This replaces and extends SPEC §6.6 (tiers) and the `modules` var.

---

## 4. Entity registry

Each word in a table name maps to fixed key columns.

| word | key columns | kind |
|---|---|---|
| `person` | `person_id` | primary |
| `segment` | `segment_id` | primary |
| `gift` | `gift_id` | primary |
| `cohort` | `cohort_type`, `cohort_year` | primary |
| `year` | `fiscal_year` | time |
| `month` | `month_end_date` | time |
| `age` | `age_months` (cohorts), `age_days` (future campaign curves) | time since a start |
| `breakdown` | `breakdown_by`, `breakdown_value` | split |
| `test_option` | `outcome_window_days`, `holdout_pct` | setting |
| `kpi` | `kpi_id` | setting (custom KPIs only) |
| *future:* `activity`, `recurring_plan`, `experiment`, `experiment_arm`, `campaign`, `channel` | see §9 | |

**Compound words** are allowed only when their columns can't be separated. Precedent: entities in feature stores and semantic layers, and hubs and links in Data Vault.

---

## 5. Rules

### 5.1 Both public tiers
1. **The name lists the grain.** Every key column is implied by a word in the name: no hidden keys.
2. **One table per grain per tier.** A new number at an existing grain is a new column.
3. **The grain is tested.** The description starts with "One row per …", and a uniqueness test covers the key columns.
4. **Repeat attributes, never measures.** A table may repeat descriptive attributes of a coarser entity (region, channel, stage), because people group by them. It never repeats measures of a coarser entity (e.g. `lifetime_giving` on a gift row), because people sum them.
5. **Contracted columns.** Adding a column is MINOR. Renaming, removing or changing the grain is MAJOR.
6. **Standard columns are identical for every client.** Client-defined columns are allowed only on **person-grain** tables and only with a `cust_` or `attr_` prefix. Lists that generate columns (KPI windows, stage horizons) are fixed by the engine.

### 5.2 Foundation
7. **Facts and definitions, not answers.** Atomic or periodic-snapshot grains; ingredients next to every derived value; forward outcomes included.
8. **May be large and technical.** It's documented for analysts who know dbt and SQL.
9. **Columns of different kinds are labelled.** Running totals and rolling windows (`net_giving_12m` on a monthly row) are *not* summable across rows, and the column descriptions say so.

### 5.3 Certified
10. **At most three grain levels:** one primary, an optional time, an optional split or setting. Bridges join two primaries. Why: every extra level is one more filter a business user, a dashboard or an AI must get right, or the number is silently double-counted. When a table needs a fourth level, split it by kind (e.g. one cohort table per cohort type) instead.
11. **Safe to drag and drop:** summable columns are summable, and every rate ships with its numerator and denominator.
12. **Built only from foundation** (directly, or through `mtr` statistics computed from foundation).
13. **One split level at most.** For several splits:
    - on additive numbers: use foundation person or gift tables and split in BI or SQL;
    - on engine statistics: a configured **crossed breakdown** (`region × channel`) counts as one split;
    - custom KPIs go in one long table, `pocore__segment__kpi`.

### 5.4 Both
14. **Build only what's used.** The registry is a vocabulary, not a promise to build every grain.
15. **New primary entities need a decision record** in the SPEC.

### 5.5 Consumers (Supporter Insights and anything like it)
Anything a report shows, an analyst can rebuild in two documented steps: foundation → certified (rule 12,
each table's description), then certified → report by plain arithmetic. Reporting is mechanical.
16. **Consumers read certified tables**, like any BI tool. If a report needs a number the certified
    tables don't have, the fix is a certified table or column that passes these rules, never a
    report-shaped side table.
17. **Exports only for what can't be certified:** report configuration (settings, dimensions, measures,
    and any engine constant the report needs, e.g. the test-planning z value) and the privacy-safe
    "Build a group" cube. An export never re-implements engine logic.
18. **No business rules in the report.** It filters, sums, divides, compares and formats. Statuses,
    windows, caps, fiscal years and formulas are defined once, in the engine. The one exception, the
    test-size formula on "Build a group" (populations nobody configured, so nothing to pre-compute),
    uses the engine's formula and constants from the settings export.
19. **Every number on the page has a recipe:** table + filter + formula, listed in pocore-insights'
    RECIPES.md. A number without a recipe is a design error.

**Kimball mapping** (useful for handover):

| table has… | fact-table type | e.g. |
|---|---|---|
| no time word | current snapshot or dimension | `foundation__person`, `pocore__segment` |
| `__month` / `__year` | periodic snapshot | `foundation__person__month`, `pocore__person__year` |
| `__age` | cohort / accumulating | `pocore__cohort__age` |
| `gift` | transaction fact | `foundation__gift` |

---

## 6. What v0.2.0 builds

Mostly the existing engine, reorganised into the two public tiers, with **one genuinely new table** (`foundation__gift`) and the old serving tables rebuilt as cuts of foundation.

### 6.1 Foundation (4 tables)
| table | one row per | holds | comes from |
|---|---|---|---|
| `pocore_foundation__person` | person | contract attributes, `attr_*`, current state (latest snapshot values: stage, days since last gift, 12-month and lifetime giving, recurring status) | `can__people` + latest snapshot |
| `pocore_foundation__gift` | gift (incl. refunds) | contract columns, plus `is_kpi_eligible`, `is_qualifying` (counts as "gave"), `is_recurring_payment`, `is_first_gift`, `is_reactivation_gift`, gift number for the person, days since previous gift, **stage at time of gift**, repeated person attributes | `can__gifts` + new enrichment (logic exists today inside `kpi_outcomes` and the snapshot) |
| `pocore_foundation__person__month` | person × month-end | **ingredients** (all snapshot features) and **derived** values (stage, flags), plus **forward outcomes** (`gave_90d`, `revenue_90d`, `retained_180d`… with `is_complete_*`) | today's `ftr__donor_snapshot` + `ftr__kpi_outcomes`, merged (same grain) |
| `pocore_foundation__person__segment__month` | person × segment × month-end | membership history | today's `seg__membership` |

That gives advanced analysts:
- who people are (`__person`);
- what they did (`__gift`);
- what was true about them at each month-end and what happened next (`__person__month`);
- which groups they were in (`__person__segment__month`).

That's enough to rebuild any certified table, or to disagree with it.

### 6.2 Certified (10 tables + 2 admin)

**Changed during the build:** the plan merged donor cohorts and sustainer LTV into one `__cohort__age`. They are different grains: first-gift cohorts follow *calendar fiscal years*, sustainer cohorts follow *months since starting*. One table would need an `age` column meaning different things on different rows, so they are `pocore__cohort__year` and `pocore__cohort__age` (+ `__breakdown` for the per-channel CPA/LTV). The old "all start years mixed" sustainer rows are dropped: pool cohorts from the counts instead. Sustainer horizons now only set how many months get a row, never which columns exist.
| table | one row per | holds | replaces |
|---|---|---|---|
| `pocore__person__segment` | person × segment (latest) | the roster: membership, entry date, repeated person attributes for display | `segment_roster` |
| `pocore__person__year` | person × fiscal year | that year's giving (summable), movement status, `stage`, `stage_1y_ago`…`stage_3y_ago` | new; **replaces `stage_transitions`** |
| `pocore__segment` | segment (latest) | size, headline rate, detectable lift, testable?, value per point | `segment_summary` |
| `pocore__segment__month` | segment × month-end | size, entering/leaving, rates with numerators and denominators | `segment_trend` |
| `pocore__segment__breakdown` | segment × breakdown value (latest) | same as `__segment`, split | `segment_summary_by_slice` |
| `pocore__segment__test_option` | segment × window × holdout | the test design menu | `test_planning` |
| `pocore__year` | fiscal year | movement counts, retention, finance totals | `donor_movement` |
| `pocore__cohort__year` | cohort × fiscal year (`cohort_type = 'first_gift'`) | members who gave each year by status, % of cohort, revenue | `donor_cohorts` |
| `pocore__cohort__age` | cohort × month of life (`cohort_type = 'first_recurring'`; sustainers module) | survival, revenue, LTV to date, CPA, LTV:CPA | `sustainer_ltv` (whole cohorts) |
| `pocore__cohort__age__breakdown` | cohort × month of life × breakdown value (acquisition channel) | the same, per channel | `sustainer_ltv` (by channel) |
| `pocore_admin__health` | check | project health, plus new checks that tables agree (below) | `project_health` |
| `pocore_admin__reconciliation` | sign-off totals | every gift once | `reconciliation` |

**No certified `__person`:** the person grain lives in foundation. Business users get people through the roster (`__person__segment`) and `__person__year`. That avoids two tables at the same grain with subtly different columns.

**Stage transitions → `__person__year`:** the Sankey is "count people by `stage_1y_ago` → `stage` for one year", and clicking a flow gives the people behind it.

**New consistency checks** (enforced by tests, reported in health):
- `__year` totals = sums of `__person__year`;
- `foundation__gift` ties exactly to the `gifts` input;
- certified segment sizes = counts in `foundation__person__segment__month`.

### 6.3 Size (500k people)
| table | rows |
|---|---|
| `foundation__person__month` | ~36M, wide. Cluster by `month_end_date`. |
| `foundation__gift` | ~5–10M. Cluster by `gift_date`. |
| `pocore__person__year` | ~5M. Cluster by `fiscal_year`. |
| everything else | small |

---

## 7. Client projects

```
client project
  models/conform/     ← the conform (the work we sell)
  models/custom/      ← their opinions and extensions, client prefix
      ref('pocore__person__year')                    certified
      ref('pocore_foundation__person__month')        foundation (the usual starting point)
      ref('pocore_group__power')               ⚠ internal: at your own risk
  dbt_project.yml vars ← custom segments (and later custom features/outcomes, §9)

po_core package       ← never edited per client
```

- **Use as-is:** connect BI to `pocore`.
- **Build on foundation (the normal path for a different opinion):** custom models in the client's project, client prefix. They keep receiving engine upgrades.
- **Anything needing engine statistics for a custom group** (baselines, power) goes through config (custom segments), not custom SQL.
- **If a custom model replaces a certified number, rename it** (`client_retention_rate`), so two definitions never share a name.
- **Promotion:** when a client's opinion proves better, or the same extension is built for 2–3 clients, it moves into certified (or foundation) in the next release.
- **Answering nuanced questions:** standard questions are answered in certified; one-off questions with simple SQL on foundation (or an analyst agent: grain-named tables with "One row per …" descriptions are ideal agent input); repeated questions become certified columns.
- **License:** the repo is public with no LICENSE, which means *all rights reserved*. Decide before the clean `po-core` release.

---

## 8. How the internal layers work (reference)

| layer | question | notes |
|---|---|---|
| `can` | what did the client give us? | thin passthroughs; contract tests |
| `ftr` | what was true about each person at each month-end (**backward**: `gift_date <= snapshot_date`), and what happened after (**forward**: `gift_date > anchor_date` within N days)? | "As of, no peeking": every month-end is replayed as if it were today. Recent anchors with unfinished windows are flagged `is_complete = false`. |
| `seg` | which segment was each person in, each month? | segments are rules over the snapshot columns, so a new segment is config |
| `mtr` | what do groups add up to, and what could a test detect? | the statistics: pooling, seasonality, power. Reads foundation. |

**Feature vs outcome:** "gave in the *last* 90 days" (backward from the row's date) is used to *choose* people. "Gave in the *next* 90 days" (forward from the row's date) is used to *judge* results. Both are usually in the past relative to today.

**Events vs states:** events (gifts, revenue, first gifts) roll up to any period, so use `foundation__gift`. States (stage, active, retained) are measured *at* a date and don't sum, so use snapshots (`__person__month`, `__person__year`, `__segment__month`).

**Counting people vs counting events:** decide what you're counting first.
- Counting people: event conditions become person features.
- Counting gifts: person attributes are repeated on gift rows.

---

## 9. Future direction (designed, not built)

All of this is **additive**: it can arrive later without breaking anything in v0.2.0.

### 9.1 Activities: "did X, did Y, X but not Y"
Gifts, email clicks, event attendance, petitions and calls are **activities at different grains that roll up to a person**.
- **Contract:** an optional `activities` input with one shape: `person_id, activity_type, activity_date, amount, campaign_id, attributes`. New sources become new activity types, not new SQL.
- **Foundation:** `pocore_foundation__activity` (transaction fact).
- **Scale rule:** high-volume activities are **pre-aggregated to person × month × activity type** first. Features are then rolling sums over monthly buckets, so cost grows with people × months, not with activity volume. Windows are month-aligned (3 months ≈ 90 days). Day-precise windows remain for gifts and anchored outcomes.

### 9.2 Features and outcomes as config
The engine's mechanism is **one step**: activity + direction (backward/forward) + window + aggregation (count / sum / exists / min / max / last date) + an optional simple filter (equals, in list, ≥, ≤ on activity columns).
```yaml
custom_features:
  - {name: cust_clicks_90d,        activity: email_click, window_days: 90,  agg: count}
  - {name: cust_gave_spring_2025,  activity: gift, filter: {campaign_id: spring_2025}, window_days: all, agg: exists}
custom_outcomes:
  - {name: cust_clicked_30d,       activity: email_click, window_days: 30,  agg: exists}
```
- **Standard** features and outcomes are defined by the engine, fixed, and the same for every client. **Custom** ones live in client config with a `cust_` prefix.
- Custom features appear on `foundation__person__month` (history) and `foundation__person` (current). Custom outcomes can be a segment's KPI, with statistics in `pocore__segment__kpi`.
- **"X but not Y"** is a segment rule over two features.
- The build fails clearly on an unknown activity type or a reused standard name.

### 9.3 Anchored outcomes: "after X, did Y?"
Outcomes measured from each occurrence of an activity, not from month-ends:
```yaml
anchored_outcomes:
  - name: gave_after_spring_click
    anchor: {activity: email_click, campaign_id: spring_2025}
    outcome: {activity: gift, window_days: 14, agg: sum}
```
That's the same mechanism as experiment launches (which are anchors too).

### 9.4 Deliberately not built: a sequence language
"A, then B within 7 days, then C, excluding D" needs a query language in YAML, and activity × activity joins that get expensive at scale. **Two or more ordered steps are a custom model** in the client project, on foundation tables. Repeated sequences get promoted to a standard anchored outcome.

### 9.5 Future entities
| entity | tables |
|---|---|
| experiments | `pocore__experiment`, `pocore__experiment_arm` (readout), `foundation__person__experiment` (the client's assignment input, conformed and checked; §9.6) |
| campaigns (decision record: attribution) | `pocore__campaign`, `pocore__campaign__age` (`age_days`), `pocore__campaign__breakdown` |
| marketing spend | `pocore__channel`, `pocore__channel__month` |
| recurring plans | `foundation__recurring_plan` (start, stop, reason) |
| contacts / email | an activity type (§9.1), plus a health check: were holdout people contacted? |
| gift splits | an optional allocation input; `pocore__fund__year` |

Use clicks, not opens: Apple Mail Privacy Protection inflates opens.

### 9.6 Experiments: assignment is an input, not something the engine creates

The engine doesn't run tests, people do. So the engine never creates or stores who is in which group (that would be the one stateful, write-once thing in an otherwise idempotent engine). Instead:
- **Optional contract inputs:** `experiment_assignments` (`experiment_id`, `person_id`, `arm`, `assigned_date`) from whatever tool ran the test, and `experiments` (pre-registered KPI, window, intended holdout %, α/power).
- **Readout:** forward outcomes anchored on `assigned_date` (the §9.3 mechanism), compared between arms.
- **Checks, because the input can't be trusted blindly:** group sizes vs intended holdout, balance at launch on giving history (`foundation__person__month` as of `assigned_date`), one active experiment per person, and later contamination (holdout contacted?). Results carry a "trustworthy?" flag.
- **Test planning is unchanged** (pure analysis, used before a test is set up). Optional helper: a deterministic hash-based suggested split clients can export.
- Nothing in v0.2.0 depended on the old write-once design, apart from comments that have been removed.

---

## v0.3.0: populations, configured; exploration on foundation (2026-11-18)

**Boundaries (decided):**
- **dbt first.** The engine produces **foundation** (tested facts, for all exploration) and **certified population summaries**: the standard metric set (size, same-season rate, value per point, detectable lift, monthly trend, test options) for every configured population. Fundraisers think in populations of people; certified answers "how is each population doing, and is it worth testing?".
- **Configuration is done by us** (SQL rules in config; no friendly syntax layer, no separate segments file yet).
- **Exploration happens on foundation:** example SQL (`analyses/pocore_segment_explorer.sql`) and one starter Lightdash explore in the demo. No viewer product yet; revisit when a client says what their people will use.

**Changes:**
1. **Everything is a segment.** `__segment__breakdown` and the `baseline_breakdowns` var are removed (setting the var now fails with a pointer to `split_by`). Breakdowns were only a shortcut for writing many segments, and having two concepts was confusing.
2. **`split_by` on a segment** also creates one segment per value of a low-cardinality column (`<id>__<value>`, label "Lapsed — Web"). Split rows carry `parent_segment_id`, `split_by`, `split_value`, and add up to the parent.
3. **Segment sets** (`segment_sets` var): listed segments in priority order, each person in the FIRST one they match (`<set>__<segment>`, labels numbered "1. …", "2. …"), plus optional `include_remainder` ("Everyone else"). A set's populations don't overlap and add up to the whole population. Set rows carry `segment_set_id` and use their parent's KPI and window; the remainder uses the defaults.
4. **`pocore__person__year` → `pocore_foundation__person__year`, `pocore__person__segment` → `pocore_foundation__person__segment`.** They are person-level rows (exploration material), not population summaries.
5. **Fix: segments with no completed outcome window no longer vanish** from the certified tables (a new custom segment, a new split value). They appear with their size and empty rates.

**Certified after v0.3.0:** `pocore__segment`, `pocore__segment__month`, `pocore__segment__test_option`, `pocore__year`, `pocore__cohort__year`, `pocore__cohort__age` (+ `__age__breakdown`, the sustainer per-channel cut: a cohort split, kept as is for now).
**Foundation after v0.3.0:** `__person`, `__gift`, `__person__month`, `__person__segment__month`, `__person__segment`, `__person__year`.

```yaml
segments:
  - id: cust_lapsed_v1
    label: "Lapsed"
    rule: "lifecycle_stage = 'lapsed'"
    split_by: acquisition_channel        # optional
segment_sets:
  - id: set_lapsed_value_v1              # must look like set_<name>_v<N>
    segments: [cust_lapsed_500_v1, cust_lapsed_100_v1, std_lapsed_v1]
    include_remainder: true              # optional; remainder_label optional
```

---

## v0.3.1: Supporter Insights export (2026-11-18)

- **New tier `export`** (schema `pocore`, module `pack`, on by default): tables shaped for one consumer, Supporter Insights (`pocore-insights`, its own repo).
  - `pocore_export__insights_cube`: one row per period (now / recent / same_season) × combination of the client's dropdown values; people, gave, revenue of givers and non-givers. Counts and sums only. Portable SQL (dbt macros), tested: the "now" rows add up to the population.
  - `pocore_export__insights_settings`: client name, window, holdout, minimum group size, engine version, as_of.
  - `pocore_export__insights_dimensions`: the dropdowns and bands, including the band SQL the report writes into the segment rules it generates.
- **All client config lives in the client's dbt project** (`vars: po_core: pack:`; defaults and validation in `macros/client_config/pocore_client_config__insights_settings.sql`). The engine and the report are client-agnostic.
- **The report reads through dbt** (`dbt show`, using the client's profiles.yml and environment login): no credentials of its own, no warehouse-specific code. It checks `engine_version` and fails clearly if incompatible.
- **Delivery:** a step right after `dbt build` in the client's job (`pocore-insights build --project-dir . --target prod`), so a pack only ships when the engine's tests pass. Engine pinned by git tag, pack by version (also a git tag); both semver.

---

## v0.3.2 – v0.3.5 (2026-11-18)

- **v0.3.2** `standard_splits`: break down the standard groups from config (no duplicate custom copies).
- **v0.3.3** person features `reactivations_lifetime`, `days_since_reactivation` (as of each month-end); one shared column list (`pocore_snapshot_columns`) for `foundation__person` and `foundation__person__month`, with a test that the two agree on every shared column.
- **v0.3.4** actual (uncapped) revenue per person on `pocore__segment__month`; `revenue_cap` in the report settings.
- **v0.3.5** a third measure, `started_monthly`: signed up to a new monthly plan within 30/90/180/365 days (gift flag `is_first_recurring_payment`). Groups can use it as their `primary_kpi`.
- **v0.3.6** "Planning Pack" renamed Supporter Insights. One list per engine concept, so a new one is added in one place:
  - `pocore_engine_config__measures()`: every group measure, with how it reads ("gave within {days} days") and whether its windows add up (false for `retained`). Exported as `pocore_export__insights_measures`; the report words its charts from it.
  - `pocore_engine_config__active_days()` (365): the single 12-month line behind "active", "lapsed" (twice it) and a win-back gift.
  - `pocore_engine_config__lifecycle_stages()`: stage labels and order. The stage logic stays written out in the person snapshot; a `lifecycle_stage` insights dimension without bands gets these labels as bands. A test fails if a stage has no label.
- **v0.3.7** the group's own measure on `pocore__segment__month`: `primary_kpi`, `primary_window_days`, `primary_rate` / `primary_count` / `is_primary_complete` (headline window) and `primary_rate_<N>d` / `primary_count_<N>d` (every window). Simple questions ("this group's rate over time") need no CASE over measure columns, in SQL, BI tools or the report. Primary choices single-sourced in `pocore_sql__primary_choices()` (shared with `pocore__segment`).
- **v0.3.8** what `ftr` means, and custom rollups.
  - **`ftr` = one model per "what one row is".** Row-level, one per input source: `pocore_event__gift` (was `gift_flags`; now carries the gift's contract columns plus the engine's definitions). Person × month-end: `pocore_rollup__person__month_end_lookback` (was `person_snapshot`; looking back) and `pocore_rollup__person__month_end_lookahead` (was `kpi_outcomes`; looking ahead).
  - **Source rule:** person-level models read a source only through its row-level `ftr` model (gifts only from `pocore_event__gift`, never `pocore_input__gifts`), so each definition lives once.
  - **Segments read only `_lookback`:** rules run on a table with no future columns, so a rule can't peek. `foundation__person__month` joins lookback + lookahead for analysis.
  - **Standard rollups** (every client): `largest_gift_lifetime`, `largest_gift_12m`, `last_gift_amount`.
  - **Custom rollups** (var `rollups`, macro `pocore_client_config__rollups`): `{source, agg, column?, label?, where?, window}` → column `rollup_{source}_{agg}[_{column}][_{label}]_{window}`, built as of each month-end from gifts on or before it (no peeking by construction). Refunds per D6: `sum` is net, other aggs ignore refunds. A `where` needs a `label`; change the `where` → change the label.
  - **Column contract:** standard columns are the same for every client; `attr_*` (sent in by the client) and `rollup_*` (computed from the client's config) vary by client.
  - Also: one macro per file; `pocore_client_config__as_of_date()`; `is_recurring_signup` → `is_first_recurring_payment`.

## v0.4.0: the pipeline, the foundation star, modules (2026-11-20)

**The pipeline** (always built; every new source goes through the same steps). Two lanes:

```
input -> entity (who/what exists) -----------------------------> foundation star
input -> event  (what happened)  -> rollup (one person, per period) -> foundation star
```

| Step | One row is about | Pattern | Reads |
|---|---|---|---|
| `input` | a contract record | select contract columns, cast types; no logic | the client's conform models |
| `entity` | one thing that exists (a person) | join its attributes once; engine-standard attributes would be derived here | `input` |
| `event` | one thing that happened (a gift) | label each row with the engine's definitions; no aggregation | `input` |
| `rollup` | one person over a period | aggregate ONE person's events per period | `event` (+ `entity`) |
| `foundation` | the star | select, rename, join; **never calculate** | `entity`, `event`, `rollup`: **never `input`** |

Only `entity`, `event` and `admin` (which checks the inputs) read `input`.

**Folders are numbered by step** so the file tree shows the order: `1__input`, `2__entity` and
`2__event` (parallel lanes share a number), `3__rollup`, `4__foundation`, `5__modules`, `9__admin`
(checks on everything, so it sits apart). Model names don't carry the numbers.

**The foundation is the only base; certified is a tier, not a step.** Every module reads only the
foundation and keeps its private workings in its folder and its PUBLIC outputs in a `certified/`
subfolder (schema `pocore`, tag `pocore_certified`): `5__modules/required/group/certified/`
(pocore__segment, __segment__month, __segment__test_option, __person__segment),
`.../movement/certified/` (pocore__year, __cohort__year, __person__year),
`5__modules/optional/cohort/certified/` (pocore__cohort__age, __age__breakdown). Analysts and BI use
the foundation and certified tables only; module workings and earlier steps are internal.

**v0.19.0 (breaking): bands live on columns; test / control; "Start from" boxes.**
- **Bands on columns, defined once.** `people_extra_columns` entries are always `- name: x` (the plain string form
  stops the build with the new form), optionally with `bands` -> `attr_x_band` next to `attr_x` everywhere person
  columns go (group rules, foundation, `pocore__person__group`, the report). New var `acquisition_channel_bands` ->
  `acquisition_channel_band` (a copy of `acquisition_channel` without it). Engine band columns: `first_gift_band`
  (labels now "Under $25" ... "$1,000+", "No gift yet" instead of null) and new `lifetime_giving_band`. One list:
  `pocore_engine_config__bands()`. A band is `{label, values: [...]}` or `{label, min, max}` (min inclusive, max
  exclusive); one kind per column; overlaps stop the build; values in no band get the column's missing label
  (default "Not recorded"). Helpers: `pocore_helpers__check_bands`, `__band_case`, `__band_labels`.
- **Adding a column is not showing it.** `people_extra_columns` puts a column in the foundation and group rules;
  only `module__insights.dimensions` puts it in the report.
- **Report dimensions are `{name, label, section}` only** (`bands` on a dimension stops the build, pointing to column
  bands). section: who / giving / reach (default: who for person columns, giving otherwise), exported on
  `pocore_export__insights_dimensions`. At most 8 dimensions. Values in order are exported for lifecycle stages and
  band columns. Defaults shrink to columns every client has: lifecycle stage, lifetime giving band, first gift band
  (region and channel are client-specific). Warn test `pocore_dimension_cardinality`: a dimension with more than 8
  values today.
- **Groups can declare `boxes`** ({dimension: [values]}: lifecycle stage ids, band labels), the report checkboxes that
  make the group up exactly; the six standard stage groups have them. `pocore_export__insights_group_boxes` (groups
  whose box dimensions are all report dimensions) feeds "Start from" in the report; test `pocore_group_boxes_match`
  checks people now = the cube's count for the boxes. In the demo it caught an inexact guess ("gave in the last 12
  months" is not exactly stages sustainer + new + active: 395 vs 394), which was removed.
- **Test sides renamed** `test` / `control` (the control is whatever would normally have happened: the usual letter,
  or nothing). Config `control_pct`; columns `test_*` / `control_*`, `control_share`, `intended_control_pct`. Two
  sides only; a three-version test is sent as two tests sharing the control people.

**v0.18.0 (additive): experiment module, test results (§9.6 built).** Optional module `experiment`, on only when
var `experiment_assignments_model` is set. Tests come from config (`module__experiment.tests`: id, label, measure
(default gave), window_days (default 90), held_back_pct, group_id optional; checked by
`pocore_client_config__experiment_tests`); who was on which side comes from the client: input
`pocore_input__experiment_assignment` (experiment_id, person_id, arm `contacted` | `held_back`, assigned_date; unique
per test x person). The engine never draws a split.
- `pocore_experiment__person`: one row per test x person. Outcome with the group definitions, anchored on
  assigned_date: gifts in (assigned_date, assigned_date + window]. Capped revenue; gave_before (a qualifying gift in the
  365 days up to assigned_date).
- `pocore__experiment` (certified): one row per configured test, even with nobody assigned. Rates, difference and
  revenue only once every person's window has passed (`is_finished`). Range = difference -/+ z * pooled two-proportion
  standard error, z from the group module's alpha (the same pooled error decides `result`: lift / drop /
  no_difference / not_finished). `extra_revenue` = capped revenue per person difference x contacted people.
  Checks: `is_split_as_intended` (held-back share within `split_tolerance`, default 0.03, of held_back_pct),
  `is_balanced` (gave-before difference within the margin), `is_trustworthy` = both. Not checked yet: whether
  held-back people were contacted anyway (needs contact history), and a range for the revenue difference.
- Wording: the two sides are "contacted" and "held back", never "groups" (a group is a rule-defined population).
- Integration test `assert_experiment_readout` (hand-calculated: a finished test, a refunded gift, an unfinished
  test with a bad split, a configured test with nobody on it, assignments for an unconfigured test left out).

**v0.17.0 (additive): `pocore__channel__payback`.** One row per channel x recruiting year: cost per new donor,
raised per donor at 3 / 6 / 12 / 24 months, and the payback month. Why: "back per $1" by cohort age needed a
paragraph of notes (a ratio to decode, partial years marked †). This table puts dollars next to dollars and only
holds finished numbers (null = not yet), so a report can show it without explanation. Two grain levels.

**v0.16.0: one cost per new donor.** `acquisition_cost_monthly` and the "mostly monthly channel" rule are
removed: monthly-donor cohorts use the same cost as everyone (channel spend that year / its new donors that year,
or the client's own). Spend is already spread evenly over a channel's new donors, so the monthly donors it
recruited carry the same average cost; the rule only hid channels (the demo's monthly cost table showed face to
face alone) and was one more exception to explain. Monthly-donor cost columns now fill for every paid channel.

**v0.15.0 (additive): the one-time track's retention.** `pocore__cohort__year` gets `cohort_type =
'first_one_time'`: only people whose first gift was one-time. Monthly starters give every month, so in the
all-donor `first_gift` rows they make one-time retention look better than it is. "Gave" stays any gift that
year: going monthly counts as staying. Same grain (cohort type x cohort year x year), so rule 10 holds.

**v0.14.0 (breaking): a group is one rule.** `split_by`, `standard_splits` and `group_sets` are removed, with
the columns `parent_group_id`, `split_by`, `split_value` and `group_set_id` on the group tables. Setting any of
them stops the build with a pointer to the fix. Why: the base report has to stay simple (VISION, "Customisation
is deliberately small"). Splits and tiers were a second and third way to define a population, each with its own
rules about what adds up. Any population worth watching is written as its own custom group, and every group
reads the same way. The channel rows of the cohort tables (`__age__breakdown`) stay: they are fixed to
`acquisition_channel`, not configurable, and they answer the Acquire question.

**v0.13.0 (additive): acquisition spend as an input.** Decision record (rule 15): clients have spend reports,
not a cost per donor, so the contract takes what they have. Optional `spend_model`: month x channel x amount, vendor
optional, `channel` spelled as `people.acquisition_channel`. Foundation `pocore_foundation__spend` (month x channel x
vendor, summed). The cohort module owns the arithmetic in `pocore_cohort__person__acquisition_cost`: cost per new
donor = the channel's spend in a fiscal year / its new donors that year (by year, not month: sign-ups and first
payments fall in different months). One channel definition for grouping and costing, so they can't disagree. A
client's own per-person `acquisition_cost` still wins where given. Monthly-donor cost (collected per $1 on the
`first_recurring` rows) uses spend only where most of the channel-year's new donors started monthly: spend doesn't
say which donors it bought, so a mailing's cost per monthly sign-up would be meaningless. Spend for a channel-year
with no new donors isn't allocated. Downstream tables are unchanged (they read one per-person cost, as before).

**v0.12.0 (additive): the monthly-donor cohort wedge.** New certified `pocore__cohort_month__age`: one row per
start month x month of life for monthly donors (the `first_recurring` rows of `pocore__cohort__age`, with cohorts by
the calendar month of the first recurring payment instead of the fiscal year). Finished months only, so pivoting
`age_months` across and `cohort_month` down gives the triangle. Built from the same person x month rows
(`pocore_cohort__person__sustainer_age`), and tested to add up to the yearly table for every fiscal year x age. Whole
cohorts only (monthly cohorts by channel are too small). "Giving" is a payment that calendar month: there is no
schedule data, so quarterly or annual monthly-donors show gaps. Supporter Insights 0.8.0 shows it on Year by year.
Same period on `pocore__year`: `same_period_end_date` (as_of moved into each fiscal year; Feb 29 -> Feb 28),
`same_period_revenue` / `same_period_donors` (start of the year to that date) and `last_year_same_period_*`. A year in
progress is compared with these, never with last year's whole total (11 months vs 12, and the biggest month
missing). Built on `pocore_movement__person__year` (`amount_given_same_period`, `gave_same_period`). The bridge is
not redone on matched periods: a donor who gave last December and again this March would count as "came back".

**v0.11.0 (breaking for Supporter Insights only): consumers read certified (§5.5).**
- Removed `pocore_export__insights_group_year` and `_group_cohort` (v0.10.0): report-shaped side tables
  that re-implemented `pocore__year` and read internal tables. Superseded by:
- **Long-run windows**, `pocore_engine_config__long_windows()` = 730 and 1095 days, kept apart from the
  KPI (test) windows: no baselines, power or test options. `pocore_foundation__person__month_end` gains
  `gave_*`, `revenue_uncapped_*`, `is_complete_*` at 730 / 1095; `pocore__group__month` gains
  `gave_count_*`, `gave_rate_*`, `revenue_per_person_uncapped_*`, `is_complete_*` at 730 / 1095 and
  `is_fiscal_year_end`. "Follow a group from a fiscal year-end for 1-3 years" is now plain certified
  columns (tested against the members' foundation values). `next_gave_date` still looks 365 days ahead.
- `pocore_export__insights_settings` gains `test_z` (the client's alpha and power, as `pocore_group__power`),
  so the report's test-size maths can't drift from the engine's.
- Cost on the demo: the lookahead join grows from 1.9M to 3.5M person x gift pairs.

**v0.10.0 (additive; removed in v0.11.0): year by year for a group as of a month-end.** Two export tables for Supporter
Insights, so its "Year by year" tab can show one group at one month-end (the same choice as "What
happened"): `pocore_export__insights_group_year` (group x month-end x fiscal year: the dollar bridge
of `pocore__year` for exactly those people, before and after the month-end; balances the same way,
tested) and `pocore_export__insights_group_cohort` (group x month-end x first-gift cohort x age: the
first-gift value sums, each donor capped at their whole cohort's cap). Sums and counts only. Not
split by channel: on the demo that is ~280k rows per report (~11 MB), so the channel comparison stays
organisation-wide. Each needs `insights` plus `movement` / `cohort`.

**v0.9.0 (breaking: cohort column renames): dollar bridge, first-gift value, glossary.**
- `pocore__year` gains the **dollar bridge** (additive): `revenue = last_year_revenue + revenue_upgrade
  - revenue_downgrade - revenue_lost + revenue_new + revenue_reactivated` (tested every year), plus
  `revenue_retained`, `upgraded_donors` / `same_donors` / `downgraded_donors` and `dollar_retention`
  (retained revenue / last year's revenue; new and reactivated excluded, as the Fundraising
  Effectiveness Project does).
- `pocore__cohort__age` (+ `__breakdown`) now holds **two cohort types**: `first_recurring` (as before)
  and `first_gift` (all donors by the fiscal year of their first gift, at `module__cohort.value_horizons_months`,
  default 3, 6, 12, 24, 36): value to date uncapped and capped, `second_gift_rate`, `return_per_dollar`,
  and on the breakdown `value_index` (capped value / the whole cohort's). Always filter to one
  `cohort_type`. Columns that don't apply to a type are null. Shared SQL: `pocore_sql__cohort_age`.
- **The cap** (first_gift only): each donor's giving to date capped at the 95th percentile of the
  cohort year x age, over the whole cohort (channels share it), nearest rank (portable window
  functions). Fixed at 95 for every client so values compare across clients. It is a descriptive cap:
  the experiment cap (`revenue_cap`, fixed dollars, set before launch) is unchanged.
- **Breaking renames** on both cohort tables: `sustainers_started/_observed/_giving` →
  `people_started/_observed/_giving`, `ltv_to_date` → `value_to_date`, `paid_sustainers_*` →
  `paid_people_*`, `cost_per_new_sustainer` → `cost_per_new_person`, `paid_ltv_to_date` →
  `paid_value_to_date`, `ltv_to_cpa` → `return_per_dollar`. Monthly-donor numbers are unchanged.
  New on both types: `has_full_history` (cohort 5+ years after the first year of data, as `pocore__year`).
- Reference for the value measures: the PO Benchmarks 2026 report (Public Outreach), Appendix A and p. 29.

**Glossary (v0.9.0): one word per idea.** Kept apart because they combine:
- **Type of giving** (a person in a period): `donor` = any eligible gift; `sustainer` = at least one
  recurring payment; `one_time_donor` = gave, no recurring payments. Sustainers + one-time donors =
  donors. Gifts are `recurring` / `one_time` (the contract's `gift_type`). Labels may say "monthly
  donors"; columns say `sustainer` (it also covers quarterly and annual plans). Not built yet: a
  `giving_type` column on foundation person tables, when the first table needs the split.
- **Status** (this period vs earlier): New / Second year / Continuing / Reactivated / Reactivated -
  second year / Lost, always for a **scope**: donor status exists (movement); sustainer status ("new
  sustainer", including people converted from one-time giving) is not built yet.
- **Cohort type** (what puts someone in a cohort): `first_gift`, `first_recurring`.
- **Revenue scope**, stated in every revenue column's description: all eligible giving, recurring
  payments only, or one-time only. `revenue_from_sustainers` (by person) is not `recurring_revenue` (by gift).
- **Splits go in rows** on module tables (`breakdown_by` / `breakdown_value`), as columns on foundation tables.
- Known exception: the `started_monthly` measure (v0.3.5) keeps its name until a breaking release
  (the Supporter Insights report reads it).

**v0.8.1:** `pocore_export__insights_tenure` gains `months_from` / `months_to` (each band in months
before the row's month-end), and its labels say "before" ("that month", "1-2 years before"), so the
report can show real months ("Joined Feb-Mar 2025") and no label reads as "now". Additive.

**v0.8.0 (breaking): "segment" is now "group" everywhere, and groups have terms.**
- Rename: `pocore__group`, `__group__month`, `__group__test_option`, `__person__group`; columns
  `group_id`, `group_label`, `group_set_id`, `parent_group_id`, `people_in_group`; client settings
  `module__group: groups:` / `group_sets:`. Never a bare `group` column (SQL keyword). The unused
  `pocore_group__segment` was deleted, not renamed (`pocore__group` is the one-row-per-group table).
- `pocore__person__group__term` (certified): one row per person x group x TERM, an unbroken stretch of
  month-ends in a group (joined_month_end, left_month_end, term_number, is_joined_before_data). Built from
  `pocore_group__membership__month`, so month-end precision. It lives in the group module, NOT the
  reserved `2__interval` lane: that lane reads inputs, but group membership is decided from the month-end
  snapshot. Tested against people_entering / people_leaving.
- `foundation__person__month_end.next_gave_date`: the first qualifying gift in the 365 days after (same
  gifts as gave_<N>d, tested).
- Setting `module__group.tenure_bands_months` (default [1, 2, 3, 4, 6, 12, 24]).
- Exports `pocore_export__insights_tenure` (how long a group's people had been in it) and
  `pocore_export__insights_next_gift` (the calendar month of their first gift after, 1-12; adds up to
  gave_365d) for the report's "What happened" tab: one group at one month-end.
- `analyses/pocore_group_at_a_time.sql`: the same views for ANY range of month-ends, each person once,
  from certified + foundation tables only. The handover when a client outgrows the report (BI / SQL).
- Report: pocore-insights 0.5.0 needs engine >= 0.8.0.

**v0.7.2:** `foundation__gift` gains `is_first_recurring_payment` (a new monthly sign-up); new export
`pocore_export__insights_month` (one row per calendar month, the last 36: new donors, win-backs, monthly
sign-ups, gifts, donors, net giving) for the report's "What happened" tab. Additive, no breaking change.

**Module settings (v0.7.0): one block per module, `module__<name>`.** A client writes only what they
change; defaults live in `pocore_client_config__module` (the only place), which also rejects unknown
settings. `module__group` (REQUIRED: segments, standard_splits, segment_sets, test-planning settings;
no `enabled`). `module__movement`, `module__cohort` (survival_months, ltv_horizons_months) and
`module__insights` (client_name, window_days, dimensions ...) are OPTIONAL: `enabled: false` switches one
off and the rest of the block can stay. Required vs optional is the engine's business (folders,
validation), never part of the client's config shape, so reclassifying a module (movement became
optional in v0.7.0) doesn't move anyone's settings.

**Input naming** (one pair per source): `input__<source>` is the contract (enforced columns and types);
`input__<source>_attr` carries that source's client-chosen extra columns as `attr_*` (not enforced, so
the contract stays strict). The settings follow the same source word: `<source>_model`,
`<source>_extra_columns`. E.g. `input__people` / `input__people_attr`, later `input__email_sends` /
`input__email_sends_attr`.

**Macros** (v0.5.0; one per file, named `pocore_<folder>__<name>` so the name says what kind it is):
`engine_config/` the engine's fixed settings (windows, the 12-month line, measures, stages, standard
groups, what counts as giving, version): change rarely, for every client; `client_config/` reads and
checks the client's `vars` (what an option does, its default); `columns/` which columns the foundation
tables have; `sql/` the generated SQL behind specific models; `helpers/` small building blocks.
Client setup never edits a macro: it's always `vars`. **Breaking in v0.5.0:** conform models calling
`pocore_default_kpi_eligible` must call `pocore_engine_config__default_kpi_eligible`.

**Reserved third lane: `interval`** (not built; add it with the first source that needs it, likely
`recurring_schedules`). For things true over a stretch of time (a monthly giving plan from start to
cancel, a membership, a volunteer role): `interval__<thing>`, one row per stretch with `valid_from` /
`valid_to`. Intervals can't be summed per period as-is, so `rollup` converts them first: into per-period values
("active days in the month") or moments ("active at month-end"). Everything else fits the two lanes:
other things that exist (campaigns, funds) and links between them (households) are `entity`; other
things that happen on a date (email sends, attendance) are `event`; reference figures (finance
totals, budgets) are read by `admin` or a module directly.

**Rollup kinds** (the name says how to add it up):
- (v0.6.0: the `__month_span` / `__year_span` tables were removed. "What happened in a period" is the gift fact plus the calendar. A monthly sum may come back later as an INTERNAL rollup building block, only if the lookback ever needs it for speed.)
- `__month_end_lookback` / `__month_end_lookahead`: a *moment* (as of / after a month-end). **Never sum across time**; sum across people at one month-end only.

**The foundation star** (the contract clients and modules build on):
- dimension `foundation__person` (who they are now, plus lineage)
- dimension `foundation__date` (the calendar: one row per day, with month, fiscal year and is_latest_month_end)
- facts: `foundation__gift` ("what happened": sum freely over people and time) and `__person__month_end` ("where they stood": a snapshot, never summed across month-ends)
- no copied attributes: join `foundation__person` on `person_id`.

**Modules** (use cases on top; each reads only the foundation). `models/5__modules/required/` (group, movement) are always built: the certified tables depend on them. `models/5__modules/optional/` (cohort, pack) each have a switch in var `modules`.
- `group`: segments. `group__membership__month` (rules see person attributes and looking-back state only, so they can't peek), `group__segment` (dimension), `group__baselines__month`, `group__power`, `group__flows__month`.
- `cohort`: people who started together, by age (`cohort__person__sustainer_age`, `cohort__sustainer__age`).
- `movement`: yearly donor status (`movement__person__year`).
- `pack`: the Supporter Insights export.

Certified gains the two person-level convenience tables that left foundation: `pocore__person__segment` (the roster) and `pocore__person__year` (the journey).

**Lineage:** `source_system` and `source_record_id` on people and gifts (required columns, may be empty, warned). **Identity resolution is conforming work** (removed from the engine in v0.6.0): conform decides who's who and puts the resolved `person_id` on every input; the engine assumes it and never matches people itself.

**Groups vs cohorts:** groups slide (re-evaluated at every month-end, measured from the calendar); cohorts are anchored (assigned once from an event, measured by each person's age since it).

---

## 10. Work list (v0.2.0)

1. **Renames:** package, prefix, `donor` → `person`, folders, schemas. No logic changes, so every number must equal v0.1.2.
2. **Fixed KPI windows** `[30, 90, 180, 365]`, no longer a client var (rule 6). `retained` only at 90/180/365 (§13.2).
3. **Warehouse trap 8: no `least` / `greatest`.** NULL handling differs by warehouse (BigQuery, Snowflake and Databricks return NULL if any argument is NULL; Postgres, Redshift and DuckDB ignore NULLs), and older SQL Server lacks them. Add a `pocore_helpers__clamp(expr, low, high)` macro (a `case` expression). Today's uses:
   - `pode_ftr__kpi_outcomes.sql` line 101;
   - `pode_mtr__segment_power.sql` line 175.

   Also reject `revenue_cap: null`, and add the trap to D10.
4. **Foundation tables** (§6.1). The snapshot and outcomes merge into `__person__month`. `__gift` is new.
5. **Re-point `mtr` and certified at foundation**, rebuilding each certified table (§6.2) with a "One row per …" description and a uniqueness test.
6. **Consistency tests** (§6.2), surfaced in health.
7. **Demo project:** `packages.yml`, rename the `donor_engine__*` views, and update `_donor_engine.yml` (Lightdash) to the new names and columns.
8. **Drop old tables** in BigQuery dev and prod (dbt never drops renamed models).
9. **SPEC:** fold this in and retire the replaced sections.

Run the integration tests after every step. Step 1 must reproduce v0.1.2 exactly.

---

## 11. Risks to watch

| risk | what we do |
|---|---|
| client-defined KPIs | standard KPIs as columns; custom ones in `pocore__segment__kpi` |
| federated organisations | `org_unit` as an optional partition key |
| wide-table bloat (`foundation__person__month` especially) | every feature must have a consumer; column groups; remove dead columns |
| attributes that change over time | say per column whether it's current or as-of; the future fix is a `person_attribute_history` input |
| a wrong grain is expensive to fix | v0.2.0 is the cheap moment; build only what's used |
| nuanced questions not answerable by drag and drop | expected and stated as a service tier (§7). Trust comes from definitions living in foundation, so ad-hoc SQL agrees with dashboards, and from consistency tests between tables. |

---

## 12. Gaps found from a worked use case: reactivating lapsed regular givers

A prospective use case: predict which **lapsed regular givers** (people whose monthly plan stopped) can be won back, in a file of millions acquired through face-to-face, digital and phone channels, proven against a random holdout.

**Covered:**
- test sizing (`__segment__test_option`);
- expected rates (baselines);
- who's worth pursuing (segments and breakdowns by time since lapse, channel, tenure);
- field completeness (conform plus health);
- (planned) the readout.

**Gaps:**
1. **A `restarted_recurring` KPI.** `gave` counts one-time gifts and *new* sign-ups only.
2. **Plan-based lapse features** (months as a regular giver, payments made, time since the plan stopped, upgrades). These need `recurring_schedules` and, eventually, `foundation__recurring_plan`.
3. **Lapse reason** (voluntary vs payment failed): an optional `cancel_reason` on `recurring_schedules`.
4. **Contact history** (§9.1). Without it, baselines mix "came back unprompted" with "came back because contacted".
5. **Contact or campaign cost**, for "reactivations per dollar".
6. **Scale:** millions of people × 72 snapshots. Uses the optimisation path (partitioning, incremental with a trailing window, shorter lookback).

**Where prediction fits:** `foundation__person__month` *is* a leakage-safe training set, with features as of each month-end and outcomes after it. A model reads it and writes scores back as a person attribute, which segments then use. This is a direct payoff of putting outcomes in foundation.

---

## 13. Decisions (2026-11-18)

1. **Framing and §6 scope:** accepted.
2. **Fixed KPI windows:** `[30, 90, 180, 365]`; 30 days is needed. `retained` is only defined for windows longer than `recurring_active_days` (45), so the fixed column set is `gave` / `revenue` at 30/90/180/365 and `retained` at 90/180/365. There is no `retained_30d` column, rather than one that is always NULL. The current compile-time error ("every window must be > recurring_active_days") becomes a per-KPI rule.
3. **Stage horizons on `__person__year`:** 1, 2 and 3 years.
4. **Certified `__person`:** undecided. Start without it (business users get people via the roster and `__person__year`); adding it later is additive.
5. **Outcomes merged into `foundation__person__month`.**
6. **Internals:** convention, not `access: private`.
7. **License:** none for now. The repo stays public and *all rights reserved*.
8. **§12 gaps 1–3:** v0.3.0 (default; not explicitly answered).
