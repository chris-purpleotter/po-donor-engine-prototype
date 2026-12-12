# Foundation + semantic layer: one place for facts, one way to ask questions

Status: agreed direction (2026-12-11), not built. Branch `dbt-1.12-metricflow`.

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
