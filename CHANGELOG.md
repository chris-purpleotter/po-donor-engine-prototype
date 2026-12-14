# Changelog

## 0.20.1

Additive, no client changes.

- `pocore_foundation__person__acquisition` gains `first_gift_date` (its time dimension), `first_gift_band`,
  `first_monthly_month` / `first_monthly_year` and `is_paid_acquisition`: person-level, so year and month tables
  (fiscal-year journey, monthly-donor months) can filter by them through the person.
- Metrics: `new_donors_with_cost`, `total_acquisition_cost`, `average_acquisition_cost` (cost per new donor; filter
  `started_monthly` for monthly donors), `sustainer_average_gift`, `sustainer_revenue_per_observed` (running sum over
  `month_number` = monthly-donor value to date).
- Known Fusion limit: a client project's own saved queries can't use the engine's metrics (`DependencyNotFound` at
  build). Query them with `mf query` instead.

## 0.20.0

Every number now comes from the foundation tables through MetricFlow (DESIGN_foundation_semantic.md, steps 1-4).
Needs dbt v2 (Fusion) to build; MetricFlow (`mf`) and pocore-insights >= 0.18 read it through a dbt Core parse.

**Removed tables, and what replaces them**

| Removed | Use instead |
|---|---|
| `pocore__year`, `pocore__cohort__year` | saved queries `donor_file_by_year`, `donor_movement_by_year`, `one_time_donors_by_cohort_year`; `fiscal_year_*` metrics |
| `pocore__person__year` | `pocore_foundation__person__fiscal_year` |
| `pocore__cohort__age` (+ `__breakdown`), `pocore__cohort_month__age`, `pocore_cohort__first_gift__age`, `pocore_cohort__sustainer__age` | `new_donor_value_by_age`, `monthly_donor_retention` (+ `_by_year`, `_and_channel`); `pocore_foundation__person__donor_age`, `__person__sustainer_month` |
| `pocore__channel__payback` | `pocore_foundation__channel__payback`, saved query `channel_payback` |
| `pocore__group`, `pocore__group__test_option` | `pocore_foundation__group`, `pocore_foundation__group__test_option` |
| `pocore__group__month`, `pocore_group__flows__month` | `snapshot_*` metrics by `person_group_month__group` (the group entity); membership in `pocore_foundation__person__group__month_end`, terms in `pocore__person__group__term` |
| `pocore__experiment` | `pocore_foundation__experiment`, saved query `experiment_results` |
| `pocore_export__insights_*` | saved queries and metrics; settings from the macro `pocore_report__settings` |

**Client project changes**

- `people_extra_columns`, `gifts_extra_columns`, `acquisition_channel_bands`: removed (the build stops and says so).
  Put the columns, and any bands as a `case`, in your conform models; the engine reads them as they are (no `attr_` prefix).
  Group rules and `rollups[].where` use the plain names.
- A client column used in `module__insights.dimensions` needs a `dimension:` line on your conform model's semantic model.
- `module__movement` / `module__cohort` settings: removed (always built).
- Optional `acquisition_cost` column on people.
- Run `dbt parse` with dbt Core before `mf validate-configs`: Fusion's manifest keeps saved queries switched off with a
  Jinja `enabled` (e.g. `experiment_results` with no test lists).
