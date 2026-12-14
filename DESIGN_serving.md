# Serving through MetricFlow and Python (design note, 2026-12-14)

Status: **proposed.** Nothing here is built. It follows a spike that reproduced the engine's test-planning
numbers from MetricFlow queries plus plain Python (below).

## The separation

| Layer | Job | Who changes it |
|---|---|---|
| **Modelling** (client conform + the engine) | Run it and the facts freshen: people, gifts, person x month-end history and outcomes, cohorts, test lists | Engine: us. Conform: the client's meaning, our work |
| **Semantic layer** (`foundation__*` + YAML copied from `integration_reference/`) | Defines the data and how it joins. Stays stable | Standard YAML: ours. Additions: theirs |
| **Serving** (MetricFlow queries + Python) | Every number a report shows: saved queries for the rows, small Python for maths SQL is bad at (running sums, ratios of sums, test statistics) | Standard reporting: ours. Custom reporting: together |

A client can stop after the first two (the engine's tables plus the standard YAML), run the standard reporting
suite on top, and that's it. Or we keep adding to their semantic layer and reporting as consulting.

`REPORTING_METRICS.md` lists the standard suite: every metric, its question, an example `mf` call and the visual.

## The spike (2026-12-14)

One segment = one `mf query --csv` (people, gave within N days and finished-window counts per month-end, with
the segment as a MetricFlow `where`), then about 60 lines of plain Python: pool the recent finished month-ends,
pool the same season last year, then the detectable-lift formula.

Compared with `pocore_segment__power` for the `gave` measure, all four windows, both lookbacks:
- demo-client dev (BigQuery): `std_lapsed_v1` (12,742 people), `std_active_v1` (13,604), `std_deep_lapsed_v1`
  (35,215): 64 numbers each, 0 mismatches.
- engine DuckDB tests: 0 mismatches beyond the 8th digit, from the engine's z-value lookup table (rounded to 6
  decimals because SQL has no inverse-normal; Python's `statistics.NormalDist` is exact).

One command-line `mf` call takes about 2 s on DuckDB and 6 s on BigQuery: a report of ~30 calls is ~3 minutes.

## What moves to serving

| Today (engine SQL) | Lines | Becomes |
|---|---|---|
| `pocore_segment__baselines__month`, `pocore_segment__power` | 429 | One MetricFlow query per segment + the Python above |
| `pocore__segment`, `pocore__segment__test_option` | 164 | Python on the same rows (headline per segment, holdout options) |
| `pocore__experiment` (readout: rates, difference, range, trustworthiness) | 207 | MetricFlow rates by test and control group + Python for the range |
| `pocore__channel__payback` (raised per donor at 3/6/12/24 months vs cost) | 198 | Probably saved queries on the person tables + Python. Check before moving |
| Report settings macros (`pocore_client_config__insights_settings`, `__segment_boxes`, `pocore_report__settings`) | 186 | The report's own config in pocore-insights, not the engine |
| `pocore_helpers__z` | 20 | Gone (Python computes z) |

About 1,200 lines of engine SQL and Jinja would become a few hundred lines of plain Python with tests.

## What stays as facts

`pocore__person`, `pocore__gift`, `pocore__person__month_end` (history and outcome columns: every baseline is a
filtered metric on it), `pocore__date`, `pocore__spend`, `pocore__person__acquisition`, `pocore__person__fiscal_year`,
the cohort person tables (`pocore__person__donor_age`, `pocore__person__sustainer_month`),
`pocore__person__experiment`.

## Open decisions

1. **How segments are written.** Today: a SQL rule in `vars` (sees every column). Through MetricFlow: a `where`
   in a saved query (sees only declared dimensions, clunkier syntax:
   `{{ Dimension('person_month__lifecycle_stage') }} = 'lapsed'`). The spike couldn't express `cust_lapsed_100_v1`
   because `net_giving_lifetime` isn't a dimension.
2. **Rosters and segment history** (`pocore__person__segment`, `pocore__person__segment__term`,
   `pocore__person__segment__month_end`): row-level lists for CRM exports and "who entered or left". Keep as small
   dbt models, replace with plain SQL on `foundation__person__month_end`, or drop if unused.
3. **Same season last year** counts back from the data-through date, not the latest month-end (data through
   13 December centres it on December last year while the latest month-end is November). Decide which is right
   before porting.
4. **Revenue measure:** its variance needs a sum-of-squares metric on `person_month_end`. "What one extra donor
   is worth" needs revenue split by whether they gave (a `gave_<N>d` group-by). Both look possible; neither tested.
5. **How Python calls MetricFlow.** pocore-insights' `semantic.py` imports dbt and MetricFlow internals, which
   any upgrade can break. Options: the documented command line (`mf query --saved-query ... --csv`, used in the
   spike) or MetricFlow's Python API (faster, not a stable public interface). Command line first.
6. **Segment columns** (branch `segment-columns`): the client SQL model and its YAML still fit (a MetricFlow
   dimension source). The engine join only matters if segments stay SQL rules. Hold the branch until 1 is decided.
7. **Where segment definitions live** if they become saved queries: the client's semantic YAML (standard segments
   in the reference, custom ones as client additions).

## Order of work

1. Decide 1, 2 and 3 (they shape everything else).
2. Add the dimensions and metrics serving needs to the reference YAML (month-end history columns as dimensions,
   sum of squares), additive.
3. Build the serving code in pocore-insights: one module per report area, each = saved queries + Python, each
   checked against today's engine tables on DuckDB and demo-client dev (as in the spike).
4. Switch the report to it; then remove the engine tables it replaces (a breaking release, with the usual
   CHANGELOG steps).
