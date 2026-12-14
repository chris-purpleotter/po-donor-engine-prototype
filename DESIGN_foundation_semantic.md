# Foundation + semantic layer: one place for facts, one way to ask questions

Status: agreed direction (2026-12-11), built through step 4 (v0.20.0). **Revised 2026-12-14 (next section): the engine
ships tables; the semantic layer is a reference the client copies.** Where the older sections below disagree with
the revision, the revision wins; each such section is marked.

## Revision 2026-12-14: the engine ships tables, the client owns the semantic layer

Status: agreed with the user 2026-12-14; tested on demo-client dev (below); not built. Branch `semantic-reference`.

### Why

Every dbt problem since step 1 came from one thing: **semantic YAML inside a package**.

| problem | cause |
|---|---|
| dbt Core can't build the engine (dbt#16142: package metrics linked under the root project) | metrics in a package |
| Fusion: a client's metric or saved query can't use an engine metric (`DependencyNotFound`) | metrics in a package |
| Fusion's manifest keeps Jinja-disabled saved queries, so `run.sh` reparses with Core before `mf` | module switches in package YAML |
| client columns can't be dimensions on the engine's semantic models, so they need a second people model (`conform_people`) | dbt applies a model's YAML only in the project that owns the model |

In dbt 1.12's YAML a semantic model is part of a model's properties, so only the project that owns a model can give
it one (tested on Fusion 2.0.19: YAML for a package's model is ignored, "Unused schema.yml entry"; the older
`semantic_models:` format builds but Fusion leaves it out of the semantic manifest). dbt's design is: **a table's
semantic definitions live with whoever owns the table.**

### The split

- **The engine package builds and tests the foundation tables**, with their column docs and tests. A client who
  copies nothing gets every table, readable with SQL or any BI tool, and writes no YAML beyond their vars.
- **The engine copies the client's own columns into the foundation**: every non-contract column of the conform people
  model goes into `pocore_foundation__person`, every non-contract gift column into `pocore_foundation__gift`, with its
  own name. A name clash with an engine column stops the build (that check exists:
  `pocore_client_config__client_columns`). One people table, one gifts table, one name per column everywhere.
- **The semantic layer (semantic models, metrics, saved queries) leaves the package** and lives in a **reference
  folder** in the engine repo, `integration_reference/` (only what a client copies), built by the test project
  `integration_tests` as a client would build it, with every module on, on every engine build (DuckDB tests,
  `check_saved_queries.py`).
- **Every client copies the reference's scaffold views** (they are the client's foundation, see Names below) and owns
  the copy. The scaffold YAML is what adds MetricFlow and the report:

| the client copies | gets |
|---|---|
| nothing | the engine's tables (`pocore__*`) only; works, but there is no client foundation |
| the scaffold `.sql` files | their foundation (`foundation__*`) for SQL and BI tools |
| the scaffold `.sql` and `.yml` files, the metrics and saved queries | plus MetricFlow, saved-query tables, the report |

### What the reference ships

Per foundation table that has a semantic model (12 today, plus the date spine; only those for modules the client
uses), a pair:

```
foundation__person.sql   {{ config(materialized='view') }}
                         select * from {{ ref('pocore__person') }}
foundation__person.yml   the table's semantic model, columns, entities and metrics (today's engine YAML for that table)
```

plus the top-level metrics and the saved queries, the report's among them. Semantic model names stay as they are
(`person`, `gift` ...), so every MetricFlow name (`person__region`) and the report are unchanged.

The scaffold sets `materialized='view'`: tested, a scaffold without it takes the client's project default (table in
demo-client). A client may change config (materialization, schema, tags); never the SQL.

### Where a client's change goes

| the client wants | where |
|---|---|
| a new column on people or gifts | their conform model (the engine copies it into the foundation), plus one `dimension:` line at the end of the `person` or `gift` scaffold YAML, under `# ---- client columns ----` |
| a new metric, or a filtered version of a standard one | their own YAML file (e.g. `_schema.yml`), with a new name; works on engine metrics now that both sit in the root project |
| a different definition of a standard metric | a new metric with its own name; the standard one stays |
| different rows or a different shape | a new model with its own YAML; a `person` foreign entity joins it to everything |
| a table instead of a view, another schema | config on the scaffold |

Not allowed: changing a scaffold's SQL (a filter changes every metric silently; a join can duplicate rows) or editing
standard metrics or saved queries. dbt allows one YAML entry per model (tested: two entries for one model fail on
Fusion and Core), so client column lines go inside the `person` / `gift` scaffold YAML, the only gold files a client
edits (user's decision 2026-12-14: one YAML file per model, maintained carefully). Only those two carry client
lines: other semantic models reach client person columns through the `person` entity.

### Upgrades

- **Engine pin only:** tables update. A patch release only adds (below), so nothing else is needed.
- **When the reference changed** (CHANGELOG section "Reference YAML changes"): replace every copied file except the
  `person` and `gift` YAML whole; for those two, take the new file and carry the client lines over. See exactly what
  changed with `git diff <old tag> <new tag> -- <reference folder>`.

### The report

The report's saved queries are in the reference, beside the standard metrics: one place to copy from, one semantic
layer, and an analyst can still run `mf query --saved-query <name>` for any report number. pocore-insights checks
the client's gold pieces against the reference version it was built for (scaffold SQL still `select *`, standard
columns, entities, metrics and the report's saved queries unchanged; client lines ignored) and stops, naming the
file to copy, when they differ. A copy of the reference file restores the standard numbers.

### Compatibility promise

What an engine-only upgrade does to a client's unchanged copy:

| engine change | effect | found |
|---|---|---|
| adds a column or table | nothing (`select *` picks it up; MetricFlow ignores it until declared) | n/a |
| adds a column clashing with a client column | the copy step stops the build, naming it | build |
| removes or renames a table | the scaffold's `ref()` fails | parse |
| removes or renames a column | the build passes; the first query touching it fails, unless `mf validate-configs` runs with warehouse checks | query (or validate) |
| changes a column's type | usually a query error | query |
| changes a column's values or meaning | nothing errors; a filter on an old value returns nothing | **silent** |
| changes a table's grain | entities are wrong, joins duplicate rows | **silent** |

So: **patch releases only add. Renames add the new column and deprecate the old one for a release. A table's grain
never changes (a new table instead). Removals and changes of values or meaning come only after a deprecation
release, in a minor release, spelled out under "Breaking" in the CHANGELOG.**

### Tested 2026-12-14 on demo-client dev

Engine `dashboard-datasets` (0.20.1) copied, semantic YAML split out into 13 scaffolds plus the top-level metrics and
saved queries, client columns copied into `pocore_foundation__person`, demo-client's `acquisition_channel_group`
moved from `conform_people` to the `person` scaffold; data through 2026-11-30:
- Fusion build 185 of 185 succeeded (the usual 3 warnings); `mf` read Fusion's own manifest, **no Core parse**.
- `mf validate-configs`: semantics 0 errors. With warehouse checks: semantic models, dimensions, measures and metrics
  0 errors; entities 6 errors, all the entity `group` (a reserved word in BigQuery: MetricFlow writes `AS group`).
- The report: **0 differences** from a baseline built the same day on the current layout (engine package with semantic
  YAML), breakdowns by `acquisition_channel_group` included.
- The four client data-set saved queries (`sustainer_value_by_month` ...) compile on Fusion and run with
  `mf query --saved-query`: the `DependencyNotFound` limit is gone.
- pocore-insights unchanged (its own Core parse works with the semantic YAML in the root project).

### Names (decided 2026-12-14)

**The client's scaffold views are the foundation**: `foundation__<grain>` (`foundation__person`, `foundation__gift`,
`foundation__group` ...), in the client's own schema. Analysts' SQL, BI tools, MetricFlow and the client's extensions
all use them; a client's own models sit beside them with the same naming (`foundation__board_member_giving`). A
filtered extension is fine for SQL and BI, but gets no semantic model repeating the person columns (MetricFlow would
see `person__region` twice): for MetricFlow a filter is a metric, or a true/false column in conform.

**The engine's finished tables are `pocore__<grain>`** in schema `<client>__pocore`, beside the existing
`pocore__person__group` and `pocore__person__group__term`: `pocore_foundation__person` becomes `pocore__person`, and
so on; the `pocore_foundation` schema goes. They keep their tests, so the views inherit tested data. In short:
**po_core builds `pocore__*`; your foundation is `foundation__*`.**

```
conform_people (client)  ->  engine internals  ->  pocore__person (engine)  ->  foundation__person (client)
```

Every client copies the scaffold views (they are the foundation); the scaffold YAML is what turns on MetricFlow and
the report. Breaking (0.21.0): a drop script for the old `pocore_foundation__*` tables, and the CHANGELOG says that
0.19's `pocore__group`, `pocore__group__test_option` and `pocore__channel__payback` were different tables (summaries)
with the names the new ones take.

Rejected names for the engine tables: `pocore_core__` (stutters), `pocore_model__` ("model" already means a dbt model,
a semantic model and the data model), `pocore_output__` (reads backwards from the client's side, where it is an
input), `pocore_build__` (clashes with `dbt build`).

### Open

1. **Rename the entity `group`** (reserved in BigQuery) before `run.sh` validates with warehouse checks; the report asks
   for `person_group_month__group` today, so the report changes with it.
2. ~~Scaffold names~~: decided, `foundation__<grain>` (above).
3. ~~Rename `integration_tests`~~: decided 2026-12-14, it stays the engine's test project. The reference is its own
   folder beside it, **`integration_reference/`**, holding only what a client copies; `integration_tests` builds it
   with `model-paths: ["models", "../integration_reference"]` (tested on Fusion 2.0.19 and Core 1.12.8: models and
   semantic YAML from a folder outside the project load, `mf query` works), so the reference is tested on every build.
4. **Optional modules** lose their Jinja switches: a client without experiments doesn't copy the experiment pair. The
   experiment tables still build only with the module on.
5. **Client gift columns** into `pocore_foundation__gift` (the test did people only).
6. Removed with this: Decisions 1, 3 and 6 below, the section "Clients: columns and metrics on their own conform
   models", the Core parse in `run.sh`, and the client-saved-query limit in the 0.20.1 CHANGELOG.

## The goal

**The foundation is a relational database with declared, tested relationships. Every number a report
or agent shows comes from a MetricFlow query over it, so an analyst can check any of them.**

- **Foundation = the core.** Tables with clear grains and keys, relationships declared (semantic layer
  entities) and tested (dbt `relationships` tests). Analysts can query it directly with SQL.
- **The engine's value is the foundation's columns:** the per-person sequence logic (lifecycle stage, movement
  status, finished outcome windows, what counts as a gift). Metrics are thin: mostly "sum this flag".
- **Modules = switches, where a switch is needed.** A module adds foundation tables, their semantic models and saved
  queries. Movement and cohort facts are always built (step 2: dbt v2 can't build a project whose metrics sit on a
  switched-off semantic model; it ignores `enabled` on metrics). Their switches turned off only their summary tables,
  and retired with those in step 4. Experiment keeps its switch (it needs the client's assignments, and has no
  metrics on its models).
- **MetricFlow = the only way numbers come out.** Reports are saved queries. The agent queries only through
  MetricFlow (no raw SQL tool). Every chart and answer names the query behind it.

An analyst can check at two levels:
1. **The total:** rerun the named query, read its SQL (`mf query ... --explain`), or add it up from the
   foundation by hand.
2. **The per-person logic** (why is this person "Reactivated" in 2023?): read that person's row.

## Decisions

Superseded 2026-12-14 by the revision above: 1 (the semantic layer moves to the reference), 3 (client columns are
copied into the foundation) and 6 (no Core parse needed).

1. **The engine package owns the foundation and the semantic layer** (new-style YAML on its own models): standard
   metrics and saved queries, the same for every client, upgraded with the package. Not a copied template:
   definitions stay enforced.
2. **Data through, not as-of.** The foundation holds everything up to the date the data is complete ("data
   through", normally yesterday). Nothing is held back in the tables. The **report period is a filter in the
   MetricFlow query** (`metric_time <= 2026-11-30`, `month_end_date = 2026-11-30`). The date table carries
   `is_complete_month` so reports and the agent can drop or label the partial latest month. Replaces the
   as-of cutoff and the `is_after_as_of` flags (2026-12-11), which go away.
3. **Clients extend on their own conform models**: extra columns get a `dimension:` line; extra metrics go on the
   same models (below). No generator, no `_custom` models, no `people_extra_columns`.
4. **The engine ships common combinations** so clients rarely need their own: growth vs last year, rolling 12
   months, shares of revenue, per-donor figures (revenue / gifts per donor, average gift).
5. **Groups and cohorts stay config-driven** (below).
6. **Build with dbt v2 (Fusion); every build runs `mf validate-configs` after `dbt build`** (Fusion skips semantic
   validation). `mf` and parse-only scripts run on dbt Core. dbt Core can't build the engine (dbt#16142).

## The foundation after this

| table | grain | module |
|---|---|---|
| `pocore_foundation__person` | person | core |
| `pocore_foundation__person__acquisition` (cost per new donor; its own table: needs gifts and spend, new donors only) | person | core |
| `pocore_foundation__gift` | gift | core |
| `pocore_foundation__date` (time spine; fiscal periods, `is_complete_month`) | day | core |
| `pocore_foundation__person__month_end` | person x month-end | core |
| `pocore_foundation__spend` | month x channel x vendor | spend input |
| `pocore_foundation__person__fiscal_year` | person x fiscal year | movement |
| `pocore_foundation__person__sustainer_month` | sustainer x month since start | cohort |
| `pocore_foundation__person__donor_age` | donor x age checkpoint (3, 6, 12 ... months after the first gift) | cohort |
| `pocore_foundation__person__group__month_end` | person x group x month-end | group |
| `pocore_foundation__group` | group (size, baseline, what a test could detect, is testable) | group |
| `pocore_foundation__group__test_option` | group x outcome window x holdout % | group |
| `pocore_foundation__person__experiment` | person x test | experiment |
| `pocore_foundation__experiment` | test (the readout) | experiment |

Every table gets a semantic model. Movement and cohort foundation tables are always built; experiment's semantic models switch off with the module.
Built 2026-12-11 (step 1b): the old public names (`pocore__group`, `pocore__group__test_option`, `pocore__experiment`,
`pocore__person__year`) are copies of the new tables until step 4 (tables, not views: an existing install already has tables by those names). Columns copied from the person table stay in
the per-person tables until step 4 deletes the summary tables that read them; they aren't declared in the semantic
layer (MetricFlow reaches them as `person__...`). Metrics on the new tables come with their saved queries in step 2.

**What can't be added up, the design can't add up:**
- A value worked out per group or test (is testable, the readout) is a **dimension** of that entity, never a
  metric: it can be shown or grouped by, not summed, and it doesn't recalculate under a filter.
- Joins only go many-to-one (MetricFlow refuses fan-out): a person row can carry its group's attributes, a group's
  value can never be repeated per person and summed.
- Snapshot counts carry `non_additive_dimension` on month-end: never added across month-ends.
- Statistics saved queries use a plain `groups` / `tests` count and group by the statistic dimensions.

## Clients: columns and metrics on their own conform models

Superseded 2026-12-14 by the revision above (client columns are copied into the foundation and declared on the
`person` / `gift` scaffold; client metrics on engine metrics work once the semantic layer is in the client project).
Kept as the record of step 4.

```yaml
models:
  - name: conform_people                       # only needed once they have an extra column
    semantic_model: {enabled: true}
    columns:
      - name: person_id
        entity: {type: primary, name: person}    # leave as is
      - name: donor_segment                      # their column
        dimension: {type: categorical}

  - name: conform_gifts
    semantic_model: {enabled: true}
    agg_time_dimension: client_gift_date
    columns:
      - name: gift_id
        entity: {type: primary, name: gift}      # leave as is
      - name: person_id
        entity: {type: foreign, name: person}    # leave as is: reaches their person columns
      - name: gift_date
        granularity: day
        dimension: {type: time, name: client_gift_date}   # leave as is: gift__gift_date is the engine's
      - name: campaign
        dimension: {type: categorical}
    metrics:
      - name: gift_aid
        type: simple
        agg: sum
        expr: gift_aid_amount
        filter: "{{ Dimension('gift__is_kpi_eligible') }} = true"   # optional, visible
```

Tested 2026-12-11 on a scratch copy of demo-client (Fusion build, `mf validate-configs`, Core parse): client gift
and person columns, an engine metric and a client metric in one query; the client metric exact against the
foundation for all 84 months, with and without the eligibility filter.

| use of a client column | how |
|---|---|
| reports, agent | MetricFlow: `person__donor_segment`, `gift__campaign` |
| analysts' SQL | join the conform model on `person_id` / `gift_id` (not copied into the foundation) |
| bands | the client writes the `case` in their conform SQL |
| report breakdowns | read from the semantic layer's dimensions |
| group rules | the group-membership model joins the client's people model, so a rule can name any of its columns |

Rules:
- Standard columns never get a `dimension:` line (the engine already makes them dimensions). Doing so fails
  semantic validation with a message naming the column.
- Don't reuse engine column names (e.g. `lifecycle_stage`): group rule SQL would be ambiguous.
- `entity` must be `primary` (`unique` fails once the model has dimensions).
- Engine rules are **visible dimensions** (`gift__is_kpi_eligible`, `gift__is_refund` ...): a client metric chooses
  its filters in plain sight. With data through, there is no cutoff to remember.

**What clients can and can't do:**
- Any question: engine metrics + filters on any dimension (theirs included). Always works, in queries and saved queries.
- Sums of their own columns: client metrics on their conform models. Works.
- **A named metric built on an engine metric** (derived or ratio, e.g. year-end share of revenue): **blocked in
  Fusion** (2.0.19 looks the engine metric up in the client project: `Dependency metric.<client>.eligible_gift_amount
  not found`). Workarounds: query filters; the engine's standard combinations; or a client view over the engine
  table with a metric summing its flag (restates a sum, never the logic). Lifts when dbt fixes it.

**Removed:** `people_extra_columns`, `gifts_extra_columns`, the `attr_` prefix, client bands and their macros.
**Migration:** nonprofit-analytics uses `people_extra_columns` (3 columns, one banded), a group rule on
`attr_giving_capacity` and two report breakdowns. On upgrade: band in its conform SQL, rule renamed, dimension lines.

## Groups and cohorts

- **Groups (segments):** config unchanged (`module__group.groups`: id, label, rule). The engine evaluates each rule at
  every month-end into `pocore_foundation__person__group__month_end`: trends, flows, tenure and test planning need
  membership over time. Rules may use standard columns, engine state, rollups and any conform column by name.
  `group` is an entity, so every metric splits by group. One-off segments need no config: a MetricFlow `where`.
- **Cohorts:** a cohort is a column on a per-person table (`first_gift_month`, `start_month`, with `month_number`);
  breakdowns by any dimension come from MetricFlow, so the engine's breakdown code goes. Later: custom cohorts as
  "a group, measured from the month each person first entered it" (entry dates already exist).
- **Rollups** stay config (per-person facts from gifts at each month-end: engine sequence logic).

## What goes away

- **Summary tables** become saved queries, deleted once each reconciles: `pocore__year`, `pocore__cohort__year`,
  `pocore__cohort__age`, `pocore__cohort__age__breakdown`, `pocore__cohort_month__age`,
  `pocore_cohort__first_gift__age`, `pocore_cohort__sustainer__age`, `pocore__group__month`,
  `pocore_group__flows__month`, `pocore_export__insights_cube`, `pocore_export__insights_month`,
  `pocore_export__insights_next_gift`, `pocore_export__insights_tenure`.
- **Payback** (`pocore__channel__payback`) moved to the foundation in step 2 as `pocore_foundation__channel__payback` (channel x recruiting year; its numbers are dimensions, like the experiment readout: the payback month is a search over months, not a sum). Saved query `channel_payback`. Always built; no rows without cost data. The spend table is also always built (no rows without `spend_model`): dbt v2 couldn't build a project without spend once spend had a semantic model.
- **Report config tables** (`pocore_export__insights_settings`, `__dimensions`, `__measures`, `__group_boxes`): the
  report calls the engine macro `pocore_report__settings` through dbt instead (step 4c; decided 2026-12-12: the
  macros are the single source of the band order and stage labels, so copying them into semantic `meta` would
  define them twice).
- **The as-of cutoff:** `is_after_as_of` flags and the metric gating on them.
- Internal helpers (`pocore_group__baselines__month`, `pocore_group__power`, `pocore_movement__person__year`) stay as
  engine internals feeding the foundation tables.

## The report

Found in step 2, for step 3:
- **"Try a different group" (the cube)** has no saved query: its dimensions are the client's `insights.dimensions`,
  so the report asks MetricFlow directly (`snapshot_people`, `snapshot_revenue_<N>d` by month-end, `gave_<N>d`,
  `is_complete_<N>d` and the chosen dimensions) and works out the periods (now, the 3 latest finished month-ends,
  11-13 months back) itself. Reconciled as totals per period; the per-dimension labels wait for 1c (bands go).
- **The group trend** reads only which month-ends have a finished window (`is_primary_complete`). That's
  `is_complete_<N>d` for the group's window, from the same query: no per-group metrics.
- **The value index** is a channel's `capped_value_to_date` / the whole cohort's: two saved-query rows divided.
- **Donor counts by status and the dollar bridge** come long (`donor_movement_by_year`); the report pivots.

Built from saved queries plus the semantic layer's metadata, through MetricFlow's Python API, with the report
period added as a filter. What stays in the report's Python is presentation: reshaping rows for charts, hiding
small groups ("–"), labelling the partial month.

## Order

Each step ships on its own and can stop there.

1. **Move.** a) Data through (its own commit: `as_of` means "data through", default yesterday; `is_complete_month`;
   as-of flags removed). b) Per-person, group and experiment tables into the foundation under the new names, with
   semantic models and `relationships` tests. c) Client-column code removed; group membership joins the client's
   people model. d) Fiscal year as a MetricFlow time unit (custom granularity on the date table); `year_*` metrics
   renamed or dropped. e) Standard combination metrics. Gate: engine tests, summary outputs unchanged for the same
   period, demo-client reconcile.
2. **Prove.** A saved query for each summary-table number the report reads (not every column), and a reconcile
   per pair: `integration_tests/scripts/reconcile_saved_queries.py` runs each saved query through MetricFlow and
   compares it with the table, through dbt's adapter, so the same checks run on the test DuckDB and on a client's
   warehouse (kept in step 4 as the permanent saved-query check, against hand-worked values). Statistics that aren't sums or ratios (the cohort
   value cap, payback month) need a decision: a per-person foundation column, or the report.
3. **Switch the report.** pocore-insights reads saved queries with the period filter. Gate: reports identical to
   today's apart from period handling.
   Done 2026-12-11 on branches (pocore-insights `step3-saved-queries` 0.17.0, demo-client `step3-as-of`): every
   number from saved queries and metrics; report data identical to 0.16.0 on demo-client dev (BigQuery). No
   separate period filter was needed: the saved queries already return every period and the report picks (the
   year picker, the finished-numbers rule). `as_of` = yesterday: the template now counts "this time last year"
   months from the latest month-end on or before as_of, as the engine does.
4. **Delete** the summary and config export tables. Update SPEC's output contract. Migrate nonprofit-analytics.
   a) Done 2026-12-12 on branch `step4-delete`: the summary tables, the old-name copies, `pocore_group__flows__month`
   and the unread exports (`insights_month`, `_next_gift`, `_tenure`) deleted; the movement and cohort switches
   removed (a client's `module__cohort.enabled` stops the build with a message). The reconcile script became
   `integration_tests/scripts/check_saved_queries.py`, permanent: each saved query against hand-worked values
   (`integration_tests/saved_query_expectations.yml`, taken from the retired table tests). Table tests that checked
   foundation logic now read the foundation (payback, group size, terms vs membership). SPEC §3 rewritten.
   Gone with the tables, unread by the report: sustainer CPA / LTV:CPA, first-gift return per $1,
   `pocore__group__month`'s per-group trend columns.
   b) 1c done 2026-12-12 on branch `step4-1c` (demo-client `step4-1c`): `people_extra_columns`,
   `gifts_extra_columns`, `acquisition_channel_bands`, the `attr_` copies and `acquisition_channel_band` removed (each
   setting stops the build with what to do). The engine reads the client's own columns from their conform models
   at run time (`pocore_client_config__client_columns`): group rules, custom rollups' `where` and the cube name them
   directly. Client bands are a `case` in conform (user, 2026-12-12: keep client config minimal; the engine bands
   only what changes per month-end). `acquisition_cost` is an optional contract column. demo-client: channel groups
   became its own column `acquisition_channel_group` with a `dimension:` line (spend uses the raw channel words, so
   the groups can't replace `acquisition_channel`); the `*_and_channel` saved queries now split by the raw channel.
   c) Done 2026-12-12 on branch `step4c` (pocore-insights `step4c`, 0.18.0): the five export tables deleted.
   The report reads settings, wording, checkboxes and "Start from" from `pocore_report__settings` and asks
   MetricFlow for the cube (month-end metrics by the client's dimensions; a client column there needs a
   `dimension:` line). Report data identical to 0.17.0 on the test project, also with the tables absent. The
   check script also checks the report's cube query and the settings macro against hand-worked values.
   Still to do: nonprofit-analytics (pins v0.19.1, so unaffected until it upgrades: its marts read
   `pocore__year`, `pocore__group__month`, `pocore__group`, `pocore__person__year`), as part of the release.

## Open questions

1. **"So far vs the same point last year"** (the Scoreboard's partial year). Step 1e found (demo-client, vs plain SQL):
   a 1-year offset grouped by fiscal year does compare the year so far with the same days last year, but MetricFlow
   shifts each day, so a leap day is dropped or doubled (2021, 2024, 2025 off by ~0.2 points). A `1 fiscal_year`
   offset is exact for whole years but compares the partial year with a whole one. By month, the 1-year offset is
   exact. The engine ships both (`*_vs_last_year` by month, `*_vs_last_fiscal_year` by fiscal year). **Decided in
   step 2:** the Scoreboard uses no offset. `person__fiscal_year` carries each person's giving up to as_of moved into
   that year (`amount_given_same_period`, `gave_same_period`, as the movement model already had) and their own
   previous year (`last_year_*`), so "so far" and "last year" are plain sums on the same row. Also found: an
   `offset_window` metric joins last year on every group-by, so a saved query grouped by anything that changes
   from year to year (`is_partial_year`, `same_period_end_date`) puts last year's numbers on rows of their own.
2. **Saved query + period:** not needed in step 3 (the saved queries return every period; the report picks). Open
   again if a report must filter a saved query by date.
3. **Reproducibility:** a report rerun later sees outcomes that arrived since. If a report must never change, it
   stores its numbers (pinned build). Every number names its query and data-through date.
4. **Small-cell suppression and person-level privacy** move to whatever shows numbers: the report, and the agent's
   MCP server (never group by person; minimum group size).
5. **Tenure and next-gift** follow a group's members over time. Step 2 found nothing reads them
   (`pocore_export__insights_month`, `_next_gift`, `_tenure` are not used by the report): deleted in step 4, not
   migrated. Saved queries for them when a BI user asks.
6. **Cost per new donor by channel** needs one channel shared by spend and people.
7. **Today's attributes applied to the past:** person attributes are current values; descriptions say so until
   attribute history exists.
8. **Query cost:** measure report and agent query cost on BigQuery; cluster the month-end table if needed.
9. **Saved-query tables for BI tools** (demo-client's generator): keep optional; check whether Fusion runs saved-query
   exports locally.
