# Design principles for the first release

Status: decided 2026-12-16, unless marked open. This round sets the major principles. When the prototype is cleaned up it is copied to a new repo and released as 0.0.1; changes after that should be tweaks. Clients pin a version, and each decides whether an upgrade is worth it.

## 1. Six table types

Every finished table has one type and a grain you can say in one sentence.

| Type | A row exists because | Examples | May be summed? |
|---|---|---|---|
| entity | the thing exists | person | count rows only |
| event | something happened | activity, gift, spend, experiment assignment, gift allocation line | yes, over time |
| snapshot | the calendar reached a date (state as of then, with that period's totals) | person × month-end, person × fiscal year | count rows; never sum across dates |
| cohort | an anchor date happened, rows measure age since it | donor age, lead age, acquisition, sustainer × month since start, person × experiment, channel payback | count rows, outcomes from the anchor |
| interval | a state held from one date to another | tier or region history (reserved) | no: a join path |
| bridge | two things are linked many-to-many | household membership (dated), soft credits | no: a join path |

Event, interval and snapshot can each be rebuilt from the others. Pick the one that fits the question: events for counting changes, intervals for durations and date-range joins, snapshots for "how many in each state at each date".

Naming (decided 2026-12-16, done in v0.24.0): finished tables `pocore__<type>__<grain>` (`pocore__entity__person`, `pocore__event__gift`, `pocore__snapshot__person_month_end`, `pocore__cohort__person_donor_age`), foundation views `foundation__<type>__<grain>`. Internal steps keep `pocore_<layer>__<grain>`; the old internal `pocore_entity__` / `pocore_event__` became `pocore_base__` so no internal name looks like a finished one. Semantic model names stay short (`person_month`); descriptions carry the type.

## 2. One event spine

Every event type lands in one spine, `pocore_event__activity`: one row per event with shared columns only (`activity_id`, `person_id`, `activity_date`, `activity_type`, `channel`, `direction`, maybe `campaign` and `amount`). Sequence labels are computed there once for every type: number per person and type, days since the previous of the same type, days since the last gift, next gift and days observed.

Each type keeps its own typed input contract and a detail table keyed by `activity_id` (gift details: refund, eligibility, schedule, qualifying; email details; mail details). The gift contract stays exactly as strict. A new event type is a new input and detail table, never a change to the spine or to gifts.

Mechanics (decided 2026-12-16):
- `activity_id` = `<type>:<id from the typed table>`, the same on every rebuild.
- `amount` is on the spine, null for events with no money. The spine is an event table, so metric rule 1 holds.
- Each type sets `is_counted`, its "real event" rule (gifts: eligible and not a refund). The spine's labels count only those, so one routine serves every type.
- Sequence labels are computed once on the spine. Stage, eligibility and the gift rules keep reading the gift detail table, so the gift contract stays strict and the rollups don't move.
- Spend is not on the spine (not tied to a person). Experiment assignments are.
- A client with gifts only has a spine of gift rows; nothing else changes for them.
- Built additively first: the spine sits beside the existing models, and tests prove its gift labels equal the gift table's before anything reads from it.

## 3. Metric rules

1. Amounts live on events. Every number has one definition.
2. Entity, snapshot and cohort tables carry only counts of their own rows and outcomes measured from the row's own date.
3. Interval and bridge tables carry no metrics. Exception: durations on an interval, with censoring.
4. A ratio's two parts must accept the same slices and cover the same time. A dateless entity count is not a denominator for a dated numerator: use a snapshot count.
5. Cumulative (rolling) metrics only on events.
6. Shape columns filter event metrics through keys on the event (`person_fiscal_year`, `person_month`). Do not copy event totals onto shapes as metrics.
7. Pre-compute only what the semantic layer cannot: per-person state as of a date, business rules (stage, segments), outcomes with censoring.
8. Metric names say what they count. Names may still change before 0.0.1.

All of these can be checked against `semantic_manifest.json` in CI.

Evidence (prototype on demo-client dev, branch `shapes-as-filters`): `donors` and `eligible_gift_amount` grouped by fiscal-year movement status tie to the fiscal-year metrics status by status. The one gap (−6,555 in 2025) is refunds in years the person gave nothing, which the fiscal-year table drops. The month-end model already meets rules 2 and 7. To retire: `fiscal_year_donors`, `fiscal_year_revenue`; the new, reactivated and retained counts become `fiscal_year_people` filtered by status; the last-year and same-period metrics move to gifts if MetricFlow's fiscal calendar supports it (untested). Redundant month-end columns: `first_gift_year`, `last_gift_year`, `is_recurring_active`. Look-alike metrics to rename: `givers` vs `donors`, `new_monthly_signups` vs `sustainers_started`.

## 4. History is recomputed

Every build recomputes everything from the inputs: same inputs, same outputs, rebuildable from scratch. The engine keeps no frozen state. Past numbers can move when late data arrives; the record of what was reported is the self-contained HTML report archived on its date.

## 5. Conform or engine

The test: would two clients do this differently because their source systems differ? Conform. Would two clients get different answers to the same question? Engine. Conform holds no business rules; the engine knows no source system.

| Item | Before the engine (conform or earlier) | Engine |
|---|---|---|
| Source duplicates | removed: one row per payment | unique source payment id test; health check flags same-day same-amount pairs |
| Split gifts | split lines combined into one payment | gift = one payment; optional `gift_allocations` input (event lines that sum to the gift) |
| Full refunds | the gift and its refund are removed before conform; the engine never sees either | partial refunds still arrive as refund rows; reconciliation notes that revenue is net of full refunds |
| Soft credits, tributes, matching | source roles mapped to a fixed list | optional `gift_credits` input (bridge), never in revenue; a matching gift is the organisation's gift plus a credit |
| Households | `household_id` supplied | optional key, defaults to `person_id`; household rollups switchable later |
| Organisations | person type set | person type in the contract; organisations get stage and segments, filterable by person type; acquisition individuals-only by setting |
| Ineligible gifts | source fields mapped to gift type | `is_kpi_eligible` from the eligible-types setting (exists) |
| Pledges | commitments mapped apart from payments | optional pledges input (cohort-style: pledged, paid, written off) |
| Fiscal year | nothing | fiscal-year column on gifts from the setting; `person_fiscal_year` and `person_month` keys as engine columns with relationship tests |
| Attribute history | dated history supplied where it exists | optional interval input, no-overlap test; date-range join in the reference project |
| Currency, time zone | one currency, organisation's local date | stated in the contract |
| Touches and other events | sources mapped to the channel list | typed input, detail table, spine (section 2) |

## 6. Order

1. Spine mechanics designed (section 2, open).
2. Hard cases in demo-data-gen and the engine fixture: non-calendar fiscal year, changing households, split gifts, soft credits, organisation donors and matching gifts, pledges, dated tier history, ineligible gifts, source duplicates, partial refunds.
3. Demo-client conform handles them; whatever the contract cannot express is the engine change list.
4. Engine changes: spine, contract changes (payment grain, person type, household key, fiscal-year column), metric retirements and renames, table renames.
5. CI: fixture build, manifest rule checks, contract tests, routing question set.
6. Copy the cleaned prototype to the new repo and release 0.0.1. Optional inputs (allocations, credits, pledges, intervals, touches) can follow as additions.
