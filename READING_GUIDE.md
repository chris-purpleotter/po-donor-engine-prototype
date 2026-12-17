# Reading guide: one number, end to end

[STUDY_GUIDE.md](STUDY_GUIDE.md) covers the code topic by topic. This guide follows **one number** from the client's
source data to the page, so you see every layer once, in order, and what each one decides. Read it with the files
open. Links to `../demo-client/` assume the two repos sit side by side, as they do under
`~/Projects/po/`. They work in VS Code, not on GitHub.

**The number.** In the demo client's report (as of 2026-12-16), the Test planning section, segment *Lapsed (13-24
months)*: **This time last year 8.3%**, measure *gave*, within 180 days. That is: of the people in this segment in
Oct–Dec 2025, 8.3% gave within the next 180 days.

```mermaid
flowchart LR
    A["1 conform<br/>(client)"] --> B["2 input<br/>contract"] --> C["3-4 person, gift<br/>entity / event"]
    C --> D["5 lookback<br/>lifecycle_stage"] & E["6 lookahead<br/>gave_180d"]
    D & E --> F["7 pocore__snapshot__person_month_end<br/>is_std_lapsed"]
    F --> G["8 foundation view<br/>+ semantic YAML (client)"] --> H["9 pocore__entity__segment<br/>pocore_sql__segment_planning"] --> I["10 template<br/>the sentence"]
```

Two questions decide the number: **who is in the segment at a month-end** (stops 3, 5, 7) and **did they give in
the 180 days after it** (stops 4, 6). Everything else counts and labels.

---

## The client's project: what the data means

**1. Conform.** [conform_gifts.sql](../demo-client/models/conform/conform_gifts.sql) and
[conform_people.sql](../demo-client/models/conform/conform_people.sql). This is the client's own code, and it is
where meaning lives. For this number it decides:
- which rows are gifts (Closed Won, not pledges or failed payments);
- `gift_type` (one-time or recurring) and `recurring_schedule_id` (which monthly series an instalment belongs to);
- `is_refund`, and `is_kpi_eligible` with its `exclusion_reason`, written as plain SQL (here every gift is cash, so
  every gift counts);
- `person_type` and `is_deceased`.

If a number looks wrong, look here first.

**2. The contract gate.** [pocore_input__gifts.sql](models/1__input/pocore_input__gifts.sql) and
[pocore_input__people.sql](models/1__input/pocore_input__people.sql) only cast to exact types, and the tests in
`models/1__input/_schema.yml` check the values. Nothing is reinterpreted. A missing column or a bad value fails here, and dbt
skips everything downstream.

## The engine: the same definitions for every client

**3. Who can be in a segment.** [pocore_base__person.sql](models/2__base/pocore_base__person.sql) works out
`is_segment_population`, which is true for an individual who isn't deceased. Every segment starts from it. It
reaches the finished table through `pocore__entity__person`.

**4. What counts as "gave".** [pocore_base__gift.sql](models/2__base/pocore_base__gift.sql) works out
`is_qualifying`, true for a gift that is:
- KPI-eligible;
- not a refund;
- either one-time, or the first payment of a recurring schedule (a new sign-up).

Routine monthly payments don't count as "gave".

**5. Who is lapsed at each month-end, looking back.**
[pocore_rollup__person__month_end_lookback.sql](models/3__rollup/pocore_rollup__person__month_end_lookback.sql),
read top to bottom:
- `month_ends`: the month-ends up to as_of.
- `donor_dates`: every person × every month-end after they were created.
- `snapshot_gifts`: each of the person's gifts dated on or before the month-end, with `is_real` (not a refund).
- `per_snapshot`: `last_gift_date`.
- `with_last_gift`: `days_since_last_gift`.
- `flagged`: the sustainer and new-donor flags.
- The final `case`: the first match wins, so a person is **lapsed** when they are neither a sustainer nor new, and
  their last real gift was 366-730 days before the month-end.

No gift after the month-end is ever used, so nothing peeks ahead.

**6. Did they give in the next 180 days, looking ahead.**
[pocore_rollup__person__month_end_lookahead.sql](models/3__rollup/pocore_rollup__person__month_end_lookahead.sql):
- `month_ends`: the same person × month-end rows as the lookback.
- `outcomes`: `gave_180d = 1` when a qualifying gift falls in (month-end, month-end + 180 days]. The month-end day
  itself belongs to the lookback side.
- The final select: `is_complete_180d` is true when those 180 days are all on or before as_of. Planning only uses
  finished windows.

**7. The finished table.** [pocore__snapshot__person_month_end.sql](models/4__finished/pocore__snapshot__person_month_end.sql) joins the
two rollups 1:1 on person and month-end. Under `-- the standard segments` it adds
`is_std_lapsed = is_segment_population and lifecycle_stage = 'lapsed'`. Now one row holds the whole question:
who they were at the month-end, and what they did after it.

## The client's project again: how it is counted

**8. Foundation view and semantic layer.** All four files are copied from [integration_reference/](integration_reference/):
- [foundation__snapshot__person_month_end.sql](../demo-client/models/foundation/foundation__snapshot__person_month_end.sql) is
  `select *` from the engine's table. It exists because Fusion ignores semantic YAML a client writes for package
  models.
- [foundation__snapshot__person_month_end.yml](../demo-client/models/foundation/foundation__snapshot__person_month_end.yml) declares:
  - the `person_month` entity;
  - `is_std_lapsed` and `gave_180d` as dimensions;
  - the metrics `snapshot_people` (sum of 1), `snapshot_complete_180d` and `snapshot_revenue_180d`. These are sums
    across people at one month-end, never across month-ends.
- [client_segments.yml](../demo-client/models/foundation/client_segments.yml): the client's own segments. The standard
  `std_lapsed` needs nothing here: its KPI is on the engine's stage list (`primary_kpi: gave`,
  `primary_window_days: 180`).

## The report: arithmetic and wording

**9. Planning.** The engine table [pocore__entity__segment](models/4__finished/pocore__entity__segment.sql) is the
macro [pocore_sql__segment_planning](macros/sql/pocore_sql__segment_planning.sql) (its header lists every rule):
- `pocore_sql__segment_list` lists the segments: one per stage (`is_std_lapsed`, KPI and window from the stage list)
  and one per `is_cust_*` column of `client_segments`.
- `segment_rows` / `segment_months` add up, per month-end, the people where `is_std_lapsed` is true: people and
  successes (`gave_180d = 1`).
- [pocore_sql__planning_periods](macros/sql/pocore_sql__planning_periods.sql) picks the month-ends: for a 180-day
  window, the finished ones 11-13 months before the latest month-end (2026-11-30), which are Oct, Nov and Dec 2025.
- `pooled` adds them up, each month-end weighted by its size, so the result is total successes ÷ total people.

  That gives `rate_same_season`, plus `same_season_from` / `same_season_to` for the label. The client's
  `foundation__entity__segment` view and the saved query `segment_planning` read the table.

**10. The page.** [fetch.sh](../demo-client/report/fetch.sh) saves the saved query as `report/data/segment_planning.csv`
(`mf query --saved-query segment_planning`). The `segments` query in
[supporter_insights.yml](../demo-client/report/charts/supporter_insights.yml) renames its columns for the table:
- "8.3%" is `rate_same_season`, formatted as a percent;
- "gave" and "180" are `primary_kpi` (worded by the query) and `outcome_window_days`;
- Oct–Dec 2025 is `same_season_from` / `same_season_to`, in the CSV though the table doesn't show it.

dbt Charts draws the table. The page works out no numbers.

---

## Check it yourself

One query against the engine's table, the same arithmetic as `pooled`. It reads about 70 MB.

```sql
 select month_end_date, count(*) as people, sum(gave_180d) as gave, countif(is_complete_180d) as finished
 from `purple-otter-demo.demo_client__foundation.foundation__snapshot__person_month_end`
 where is_std_lapsed and month_end_date in ('2025-10-31', '2025-11-30', '2025-12-31')
 group by rollup(month_end_date) order by 1
```

On dev (checked 2026-12-15):

| month_end_date | people | gave | finished | rate |
|---|---|---|---|---|
| 2025-10-31 | 10,774 | 1,128 | 10,774 | 10.5% |
| 2025-11-30 | 10,852 | 1,172 | 10,852 | 10.8% |
| 2025-12-31 | 10,671 | 395 | 10,671 | 3.7% |
| **all three** | **32,297** | **2,695** | 32,297 | **8.3%** |

The same through MetricFlow (add up the three rows):

```bash
mf query --metrics snapshot_people,snapshot_gave_180d --group-by metric_time__day \
  --where "{{ Dimension('person_month__is_std_lapsed') }} = true"
```

## Reading it critically

- **December is different.** The 180 days after 2025-12-31 run January to June, which misses year-end giving.
  The windows from Oct and Nov include December. The recent month-ends (Mar–May 2026, 3.8%) miss it for the same
  reason. That is why planning prefers "this time last year", and why this segment is flagged unstable: the recent
  rate is far from the 12-month typical rate.
- **32,297 is person-months, not people.** Someone lapsed in all three months is counted three times. That's right
  for a rate, but don't quote it as a head count. "People now" (12,742) is the latest month-end alone.
- **It describes the past; it doesn't predict.** It's what people in this state did a year ago. `value_per_point`
  builds on the same rows, and its revenue gap (givers minus non-givers) is observational, not causal.

Next: STUDY_GUIDE Session 4 (segments and test planning) for the remaining planning numbers, and Session 2 for the
rollups.
