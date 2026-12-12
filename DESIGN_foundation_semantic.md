# Foundation + semantic layer: one place for facts, one way to ask questions

Status: proposal (2026-12-11), not built. Branch `dbt-1.12-metricflow`.

## The goal

**The foundation is a relational database with declared, tested relationships. Every number a report
or agent shows comes from a MetricFlow query over it, so an analyst can check any of them.**

- **Foundation = the core.** Tables with clear grains and keys, and relationships declared (semantic layer
  entities) and tested (dbt `relationships` tests). Analysts can query it directly with SQL.
- **Modules = switches.** A module adds foundation tables, their semantic models and saved queries. Switched
  off, they don't exist. The core (people, gifts, month-ends) is always on.
- **MetricFlow = the only way numbers come out.** Reports are saved queries. The agent queries only through
  MetricFlow (no raw SQL tool). Every chart and answer names the query behind it.

An analyst can check at two levels:
1. **The total:** rerun the named query, read its SQL (`mf query ... --explain`), or add it up from the
   foundation by hand.
2. **The per-person logic** (why is this person "Reactivated" in 2023?): read that person's row. Facts are
   per person, so every count can be traced to the people in it.

## Why change

The modules grew three layers with three naming styles: the foundation, per-person tables filed under modules
(`pocore__person__year`, `pocore_cohort__person__sustainer_age`), and summary tables (`pocore__year`,
`pocore__cohort__age` ...) that MetricFlow now reproduces exactly. A number has two routes and an analyst can't
tell where facts live.

## The foundation after this

| table | grain | module |
|---|---|---|
| `pocore_foundation__person` (+ acquisition cost columns) | person | core |
| `pocore_foundation__gift` | gift | core |
| `pocore_foundation__date` | day | core |
| `pocore_foundation__person__month_end` | person x month-end | core |
| `pocore_foundation__spend` | month x channel x vendor | spend input |
| `pocore_foundation__person__fiscal_year` | person x fiscal year | movement |
| `pocore_foundation__person__sustainer_month` | sustainer x month since start | cohort |
| `pocore_foundation__person__donor_month` | donor x month since first gift | cohort |
| `pocore_foundation__person__group__month_end` | person x group x month-end | group |
| `pocore_foundation__group` | group (size, baseline, what a test could detect, is testable) | group |
| `pocore_foundation__group__test_option` | group x outcome window x holdout % | group |
| `pocore_foundation__person__experiment` | person x test | experiment |
| `pocore_foundation__experiment` | test (the readout) | experiment |

Every table gets a semantic model. Group and experiment rows hold **values worked out per group or test**
(is testable, the readout): they are attributes of that group or test and **don't recalculate under a filter**.

**What can't be added up, the design can't add up** (enforced, not just described):
- A value worked out per group or test is a **dimension** of that entity, never a metric. MetricFlow only
  aggregates metrics, so it can be shown or grouped by, not summed.
- Joins only go many-to-one (MetricFlow refuses fan-out). Person rows can carry their group's attributes
  ("people, by whether their group is testable"); a group's value can never be repeated per person and summed.
- Snapshot counts carry `non_additive_dimension` on month-end, so they're never added across month-ends.
- If a saved query needs a metric, statistics queries use a plain `groups` / `tests` count and group by the
  statistic dimensions.

## Client columns: in conform, described in the semantic layer

**The pattern:** a client adds an extra column to their conform model (`conform_people`, `conform_gifts`) and
gives it a `dimension:` line. Nothing else. The engine never copies, lists or validates client columns.

```yaml
# the client's YAML for conform_people (only needed once they have an extra column)
models:
  - name: conform_people
    semantic_model: {enabled: true}
    columns:
      - name: person_id
        entity: {type: primary, name: person}    # links it to the engine's person; leave as is
      - name: donor_segment                      # their own column
        dimension: {type: categorical}
```

Gift columns: the same on `conform_gifts`, with `gift_id` as entity `gift`. Tested 2026-12-11 on a scratch copy of
demo-client (Fusion build, `mf validate-configs`, queries add back to totals). The gift side is untested.

| use of a client column | how |
|---|---|
| reports, agent | MetricFlow: `person__donor_segment`, joined on `person_id` |
| analysts' SQL | join `conform_people` on `person_id` (not copied into the foundation: one fact, one place) |
| bands | the client writes the `case` in their conform SQL |
| report breakdowns | read from the semantic layer's dimensions |
| group rules | the group-membership model joins the client's people model, so a rule can name any of its columns |

Rules:
- Standard columns are never given a `dimension:` line (the engine already makes them dimensions). Doing so fails
  semantic validation with a message naming the column.
- Don't reuse engine column names (e.g. `lifecycle_stage`) for client columns: group rule SQL would be ambiguous.
- **Every build runs `mf validate-configs` after `dbt build`**: Fusion skips semantic validation.
- Client-defined metrics: deferred. Conform lacks the engine's flags (`is_after_as_of`, `is_kpi_eligible`), so a
  metric on conform would count refunds and gifts after as_of. Engine metric + filter on the client's dimension
  covers most needs.

**Removed:** `people_extra_columns`, `gifts_extra_columns`, the `attr_` prefix, client bands and their macros.
**Migration:** nonprofit-analytics uses `people_extra_columns` (3 columns, one banded), a group rule on
`attr_giving_capacity` and two report breakdowns. On upgrade: band in its conform SQL, rule renamed, dimension lines.

## What goes away

- **Summary tables** become saved queries, deleted once each reconciles: `pocore__year`, `pocore__cohort__year`,
  `pocore__cohort__age`, `pocore__cohort__age__breakdown`, `pocore__cohort_month__age`,
  `pocore_cohort__first_gift__age`, `pocore_cohort__sustainer__age`, `pocore__group__month`,
  `pocore_group__flows__month`, `pocore_export__insights_cube`, `pocore_export__insights_month`,
  `pocore_export__insights_next_gift`, `pocore_export__insights_tenure`.
- **Payback** (`pocore__channel__payback`) becomes a ratio metric: revenue / acquisition cost by channel and year.
- **Report config tables** (`pocore_export__insights_settings`, `__dimensions`, `__measures`, `__group_boxes`)
  come from the semantic layer's own definitions (labels, descriptions, `meta` such as a dimension's report
  section) and the vars.
- Internal helpers (`pocore_group__baselines__month`, `pocore_group__power`, `pocore_movement__person__year`)
  stay as engine internals feeding the foundation tables above; nothing reads them directly.

## The report

Built from saved queries plus the semantic layer's metadata, through MetricFlow's Python API. No `dbt show`
of engine tables. What stays in the report's Python is presentation: reshaping rows for charts, and hiding
small groups ("–").

## Order

Each step ships on its own and can stop there.

1. **Move.** Per-person, group and experiment tables into the foundation under the new names, with semantic
   models and `relationships` tests. Summary tables read the new names, so outputs don't change. `year_*`
   metrics renamed.
2. **Prove.** One saved query per summary table and a reconcile test per pair in the integration tests (DuckDB).
3. **Switch the report.** pocore-insights reads saved queries and semantic-layer metadata. Gate: the
   nonprofit-analytics and demo-client reports come out byte-identical to today's.
4. **Delete** the summary and config export tables. Update SPEC's output contract.

## Open questions

1. **"So far vs the same point last year"** (the Scoreboard's partial year). MetricFlow has period-offset
   metrics; untested whether they express "same day last fiscal year".
2. **Small-cell suppression** moves to whatever shows numbers (report, agent). Today it's split between the
   engine and the report's guard.py.
3. **Tenure and next-gift** follow a group's members over time; check in step 2 that saved queries express them.
4. **Cost per new donor by channel** needs one channel shared by spend and people (today `channel` and
   `acquisition_channel` match by value only).
5. **Provenance format:** how a report chart and an agent answer name their query (saved query name, or the
   full `mf` command).
