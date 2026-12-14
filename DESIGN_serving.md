# Serving through MetricFlow and Python (design note, 2026-12-14)

Status: **direction agreed 2026-12-14** (decisions below); serving code not built yet. It follows a spike that reproduced the engine's test-planning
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

## Decided (2026-12-14)

1. **Segments are MetricFlow filters**: each one a saved query with a `where`, in the client's semantic YAML
   (standard segments in the reference, custom ones as client additions). The month-end history columns are
   declared as dimensions so filters can use them (`net_giving_lifetime` etc.).
2. **Rosters and segment history are dropped as tables**: a roster is an `mf query` grouped by person at the latest
   month-end, exported as CSV for the CRM; who entered or left is worked out in Python when asked.
   (`pocore__person__segment`, `__term` and `__segment__month_end` go when the report no longer needs them.)
3. **Same season last year counts back from the latest finished month-end**, like every other baseline (a change
   from today's engine, which uses the data-through date).

## Still open

4. **Revenue measure:** its variance comes from a sum-of-squares metric (`snapshot_revenue_squared_<N>d`). The engine
   uses each month's sample variance (divides by n - 1); Python can do the same from the sums. "What one extra donor
   is worth" is revenue grouped by `gave_<N>d`.
5. **How Python calls MetricFlow.** pocore-insights' `semantic.py` imports dbt and MetricFlow internals, which
   any upgrade can break. Options: the documented command line (`mf query --saved-query ... --csv`, used in the
   spike) or MetricFlow's Python API (faster, not a stable public interface). Command line first.
6. **Segment columns** (branch `segment-columns`): the client SQL model and its YAML still fit, as a MetricFlow
   dimension source for segment filters. The engine join isn't needed under decision 1: rework the branch to ship
   only the example model and YAML.

## Order of work

1. ~~Decide 1, 2 and 3.~~ Done.
2. Add the dimensions and metrics serving needs to the reference YAML (month-end history columns as dimensions,
   started-monthly and sum-of-squares metrics), additive. In progress on this branch.
3. Build the serving code in pocore-insights: one module per report area, each = saved queries + Python, each
   checked against today's engine tables on DuckDB and demo-client dev (as in the spike).
4. Switch the report to it; then remove the engine tables it replaces (a breaking release, with the usual
   CHANGELOG steps).
