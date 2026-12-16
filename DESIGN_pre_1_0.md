# Before 1.0: table types, metric rules, and what conform owns

Status: draft, 2026-12-16. The goal is one breaking release before the next client starts. After that, changes are additions.

## 1. Six table types

Every finished table has one type and a grain you can say in one sentence.

| Type | A row exists because | Examples | May be summed? |
|---|---|---|---|
| entity | the thing exists | person | count rows only |
| event | something happened | gift, spend, experiment assignment, touch, gift allocation line | yes, over time |
| snapshot | the calendar reached a date (state as of then, with that period's totals) | person × month-end, person × fiscal year, sustainer × month | count rows; never sum across dates |
| cohort | an anchor date happened, rows measure age since it | donor age, lead age, acquisition | count rows, outcomes from the anchor |
| interval | a state held from one date to another | tier or region history (reserved) | no: a join path |
| bridge | two things are linked many-to-many | household membership (dated), soft credits | no: a join path |

Event, interval and snapshot can each be rebuilt from the others. Pick the one that fits the question: events for counting changes, intervals for durations and date-range joins, snapshots for "how many in each state at each date".

Naming: `pocore_<type>__<grain>`, as the internal models already do (`pocore_entity__person`, `pocore_event__gift`). Semantic model names stay short (`person_month_end`); descriptions carry the type.

## 2. Metric rules

1. Amounts live on events. Every number has one definition.
2. Entity, snapshot and cohort tables carry only counts of their own rows and outcomes measured from the row's own date.
3. Interval and bridge tables carry no metrics. Exception: durations on an interval, with censoring.
4. A ratio's two parts must accept the same slices and cover the same time. A dateless entity count is not a denominator for a dated numerator: use a snapshot count.
5. Cumulative (rolling) metrics only on events.
6. Shape columns filter event metrics through keys on the event (`person_fiscal_year`, `person_month` on gifts). Do not copy event totals onto shapes as metrics.
7. Pre-compute only what the semantic layer cannot: per-person state as of a date, business rules (stage, segments), outcomes with censoring.

All of these can be checked against `semantic_manifest.json` in CI.

Evidence (prototype on demo-client dev, branch `shapes-as-filters`, 2026-12-16): `donors` and `eligible_gift_amount` grouped by fiscal-year movement status tie to the fiscal-year metrics status by status. The one gap (−6,555 in 2025) is refunds in years the person gave nothing, which the fiscal-year table drops. The month-end model already meets rules 2 and 7. To retire: `fiscal_year_donors`, `fiscal_year_revenue`; the new, reactivated and retained counts become `fiscal_year_people` filtered by status; the last-year and same-period metrics move to gifts if MetricFlow's fiscal calendar supports it (untested). Redundant month-end columns: `first_gift_year`, `last_gift_year`, `is_recurring_active`.

## 3. Conform or engine

The test: would two clients do this differently because their source systems differ? Conform. Would two clients get different answers to the same question? Engine. Conform holds no business rules; the engine knows no source system.

| Gap | Conform | Engine | Breaking? |
|---|---|---|---|
| Source duplicates | removes them: one row per payment | unique source payment id test; health check flags same-day same-amount pairs | contract: yes |
| Split gifts | combines split lines into one payment | gift = one payment; optional `gift_allocations` input (event lines, must sum to the gift) | contract: yes; input: no |
| Soft credits, tributes, matching | maps source roles to a fixed list | optional `gift_credits` input (bridge), never in revenue; a matching gift is the organisation's gift plus a credit | no |
| Households | supplies `household_id` | optional key, defaults to `person_id`; household rollups switchable later | key: yes |
| Organisations | sets person type | person type in the contract; setting for whether organisations get stage, segments, acquisition | yes |
| Ineligible gifts | maps source fields to gift type | `is_kpi_eligible` from the eligible-types setting (exists) | no |
| Refunds | links refund to original gift | full-refund rule (decision 1) | maybe |
| Pledges | maps commitments apart from payments | optional pledges input (cohort-style: pledged, paid, written off) | no |
| Fiscal year | nothing | fiscal-year column on gifts from the setting; `person_fiscal_year` and `person_month` keys as engine columns with relationship tests | yes |
| Attribute history | supplies dated history where it exists | optional interval input, no-overlap test; date-range join in the reference project | no |
| Currency, time zone | one currency, organisation's local date | stated in the contract | no |
| Touches | maps sources to the channel list | module (`DESIGN_touches.md`) | no |
| Frozen history | nothing | optional month-end freeze (dbt snapshots), a client operations choice (decision 3) | no |
| Names | nothing | `pocore_<type>__<grain>` | yes |

## 4. Decisions needed

1. Full refund: does a gift refunded in full still make the person a donor (golden person C)? Recommendation: no. A fully refunded gift does not count for stage, first gift or donor counts.
2. Organisations: do they get lifecycle stage and segments? Recommendation: yes, with a person-type dimension; acquisition stays individuals-only by setting.
3. History: recomputed or frozen? Recommendation: recomputed by default, optional freeze.
4. Event spine (`DESIGN_touches.md`): recommendation: not before 1.0; touches arrive beside gifts.
5. Look-alike metrics: `givers` vs `donors`, `new_monthly_signups` vs `sustainers_started`: rename so each label says what it counts.

## 5. Order

1. This document; decisions above.
2. Hard cases in demo-data-gen and the engine fixture: non-calendar fiscal year, changing households, split gifts, soft credits, organisation donors and matching gifts, pledges, dated tier history, ineligible gifts, source duplicates.
3. Demo-client conform handles them. Whatever the contract cannot express is the engine change list.
4. One breaking release: every "yes" row above plus the renames.
5. CI: fixture build, manifest rule checks, contract tests, routing question set.
6. Freeze the contract: 1.0. Optional inputs (allocations, credits, pledges, intervals, touches) follow as additions.

Clients pin a version; staying on an old one is fine. The cost of many pinned versions is maintenance, so breaking changes are batched, not avoided.
