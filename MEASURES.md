# Measures: what every number means and how it is calculated

> **Out of date since 0.20.0:** written for 0.19, when the report read certified summary tables. Many tables named
> here were removed; CHANGELOG.md lists what replaces each one.

Every number in Supporter Insights is a column of a certified po_core table, picked with a filter and at most plain
arithmetic (DESIGN §5.5; `pocore-insights/RECIPES.md` maps each card). Only finished numbers are shown: a number
that doesn't yet cover everyone it describes reads "not yet", and "–" means fewer than `min_group_size` people (default 5).
Everything is "as of" the client's `as_of` date (no gift after it counts) and counts individuals only, KPI-eligible
gifts only. Years are fiscal years named by the year they end in (`fiscal_year_start_month`). Dollar figures used for
planning are capped so a few large gifts don't swing averages; there are two different caps (below). Scoreboard
dollars are never capped.

## Definitions used throughout

| Term | Exact meaning (code) |
|---|---|
| **Gave** (qualifying gift) | `pocore_event__gift.is_qualifying`: KPI-eligible, not a refund, and either `gift_type = 'one_time'` or the first payment of a recurring schedule (`gift_date` = the schedule's earliest non-refund payment date). Routine monthly payments and upgrades don't count. |
| **Started monthly** | `is_first_recurring_payment`: the first payment of a recurring schedule. |
| **Retained** (sustainers) | A recurring payment in the `recurring_active_days` (45) days up to and including the window's last day, and after the start of the window. Only 90/180/365-day windows. |
| **Month-end anchor** | Each month-end on or before `as_of`. The latest anchor is the last month-end on or before `as_of` (with `as_of` = 4 Dec, it's 30 Nov). |
| **N-day window** | Gifts in (anchor, anchor + N days]. N is 30/90/180/365 (KPI windows) or 730/1095 (long run). Complete when anchor + N days ≤ `as_of`. |
| **Revenue cap (`revenue_cap`, default $1,000)** | Group outcomes, the builder cube and test results: each person's net window giving is floored at $0 and capped at `revenue_cap` (`revenue_<N>d`). `revenue_uncapped_<N>d` keeps the actual dollars. |
| **Cohort cap (`cap_amount`)** | Acquire's "capped value": per `cohort_year` x `age_months`, the 95th percentile (nearest rank: the smallest value with ≥ 95% of donors at or below it) of `given_to_date` among observed donors with `given_to_date > 0`, over the whole cohort (all channels share it). Each donor's giving is capped at it; $0 and net-negative donors untouched. |
| **Month k (first-gift cohorts, payback)** | [first gift date, first gift date + k months). Includes the first gift. Finished ("observed") when the window's last day ≤ `as_of`. |
| **Month k (monthly donors)** | Calendar month: month 1 = the calendar month of the donor's first recurring payment, month 2 = the next calendar month. Finished when the month has ended by `as_of`. |
| **Donor status (by fiscal year)** | From `pocore_movement__person__year`, years with at least one non-refund eligible gift. New: first gift ever, or 5+ years since the previous giving year. Reactivated: previous giving year 2-4 years ago. Second year: gave last year, and last year was New. Reactivated - second year: gave last year, and last year was Reactivated. Continuing: everything else that gave last year. |
| **"not yet"** | Shown when a window or year isn't over: `is_partial_year`, `people_observed < people_started`, null `raised_per_donor_*`, `not is_finished`, null `rate_same_season`. |
| **test_z** | z(1 − alpha/2) + z(power) = 1.960 + 0.842 = 2.80 at the defaults (alpha 0.05 two-sided, power 0.8). |

## Scoreboard

Table `pocore__year`, filtered to the picked `fiscal_year`. Revenue is `sum(amount)` of eligible gifts, refunds
netted, **uncapped**.

| Measure (as labelled on the page) | Maths | Source | What it answers | Example |
|---|---|---|---|---|
| Giving this year | sum of eligible gift amounts dated in the fiscal year, up to `as_of` | `pocore__year.revenue` | How much came in | "In 2025, giving was $2,410,000." |
| Giving last year / "from $X in <prev>" | the previous row's `revenue` (lag over `fiscal_year`) | `pocore__year.last_year_revenue` | Comparison point for a finished year | "…up from $2,250,000 in 2024." |
| Up / down % (finished year) | `(revenue - last_year_revenue) / last_year_revenue`; blank if last year ≤ 0 | computed in browser from the two columns | Growth year on year | "($2,410,000 − $2,250,000) / $2,250,000: up 7.1%." |
| Year in progress: "so far (to <date>)", "by the same date in <prev>" | `same_period_end_date` = `as_of` moved into each fiscal year; same-period revenue/donors = gifts on or before it. Up / down % = `(revenue - last_year_same_period_revenue) / last_year_same_period_revenue` | `same_period_end_date`, `same_period_donors`, `last_year_same_period_revenue`, `last_year_same_period_donors` | A fair comparison while the year is open | "In 2026 so far (to December 4), $1,980,000 from 6,100 donors, up 4.2% from $1,900,000 from 6,000 donors by the same date in 2025." |
| Came from donors who also gave last year | sum of this year's giving by donors with status Second year, Continuing or Reactivated - second year. Count: `upgraded_donors + same_donors + downgraded_donors` | `revenue_retained` | How much of this year rests on last year's donors | "$2,005,000 came from 4,300 donors who also gave in 2024." |
| Came from new donors | giving by status New. Count `new_donors` | `revenue_new` | Contribution of recruitment | "$310,000 from 1,500 new donors." |
| Came from donors who came back | giving by status Reactivated (2-4 year gap). Count `reactivated_donors` | `revenue_reactivated` | Contribution of reactivation | "$95,000 from 420 who came back." |
| Donors who stopped had given / (year in progress) "haven't given yet this year" | last year's giving of donors who gave last year and not this year. Count `lost_donors` | `revenue_lost` | What attrition cost | "The 1,900 donors who stopped had given $280,000 in 2024." |
| Waterfall: Gave more / Gave less | per retained donor, this year vs their own last year: sum of increases / sum of decreases | `revenue_upgrade`, `revenue_downgrade` (counts `upgraded_donors`, `downgraded_donors`) | Movement within kept donors | "$2,250,000 + $260,000 − $225,000 − $280,000 + $310,000 + $95,000 = $2,410,000." |
| Waterfall identity | `revenue = last_year_revenue + revenue_upgrade - revenue_downgrade - revenue_lost + revenue_new + revenue_reactivated` (balances exactly) | `pocore__year` | Where the change came from | as above |
| Donors | `count(*)` of people who gave in the year = New + Returning + Came back | `total_donors` | Size of the file | "6,220 donors gave in 2025." |
| New | status New | `new_donors` | Recruitment volume | "1,500 new." |
| Returning (gave last year too) | `second_year_donors + continuing_donors + reactivated_second_year_donors` | browser sum of three columns | Kept donors | "4,300 returning." |
| Came back (after 2-4 years) | status Reactivated | `reactivated_donors` | Reactivation volume | "420 came back." |
| Stopped (gave last year, not this year) | gave in the previous fiscal year, no year row this year; "not yet" when `is_partial_year` | `lost_donors` | Attrition | "1,900 stopped." |
| Kept from last year | Returning / `last_year_total_donors`; "not yet" when `is_partial_year` | = `overall_retention` (browser recomputes it from the counts) | Overall retention | "4,300 of 6,200 donors in 2024 gave again in 2025: 69.4% kept." |
| New donors kept | `second_year_donors / last_year_new_donors`; "not yet" when `is_partial_year` | = `new_donor_retention` | First-year retention | "Of 1,400 donors new in 2024, 520 gave again in 2025: 37.1% new donors kept." |
| Footnote "Your gift history starts in <year>" | shown when any year has `not has_full_history` (`fiscal_year - first_year < 5`) | `has_full_history`, first `fiscal_year` | Early years over-count New | "New = no gift in the previous 5 years. Your gift history starts in 2019." |

Note: in a year in progress the waterfall still starts from all of last year's giving, so "Not yet this year"
(`revenue_lost`) shrinks as the year goes on; only the headline uses the same-period columns.

## Acquire

Picker "Recruited in" = `cohort_year` / `recruiting_year`, the fiscal year of the donor's first eligible non-refund
gift. Opens on the latest year whose 12-month row is finished.

| Measure (as labelled on the page) | Maths | Source | What it answers | Example |
|---|---|---|---|---|
| New donors | individuals whose first gift was in `cohort_year` (same on every age row) | `pocore__cohort__age.people_started` (`cohort_type = 'first_gift'`) | Recruitment volume | "1,450 donors recruited in 2024." |
| Gave a second gift within 12 months | `people_gave_again / people_observed` at `age_months = 12`; gave again = another qualifying gift (not the first) in month-12 window | `second_gift_rate` | Conversion to a second gift | "406 of 1,450 gave a second gift within 12 months: 28.0%." |
| Capped value, first 12 / 24 months (and the bars) | `capped_revenue_to_date / people_observed` at `age_months = 12` / `24`, each donor's net giving in the window capped at `cap_amount` | `capped_value_to_date` | What a new donor is worth, outliers tamed | "$123,250 capped giving / 1,450 donors = $85 per donor in their first 12 months." |
| "not yet" | `people_observed < people_started` (the last donor recruited hasn't reached the age) | `people_observed`, `people_started` | Don't judge an unfinished cohort | "2025 recruits at 24 months: not yet." |
| Channels: New donors | channel's `people_started`; channels with fewer than `min_group_size` hidden | `pocore__cohort__age__breakdown.people_started` (`breakdown_by = 'acquisition_channel'`, `age_months = 12`) | Volume by channel | "Face to face: 380 new donors." |
| Channels: Capped value, first 12 months | as above, within the channel, using the whole cohort's `cap_amount` | `capped_value_to_date` | Value by channel | "$142 per face-to-face donor." |
| Channels: Value index | `capped_value_to_date / cohort_capped_value_to_date` (the whole year's capped value per donor) | `value_index` | Which channels beat the average recruit | "$142 / $85 = 1.67x: face-to-face donors were worth 67% more than the average 2024 recruit." |
| Channels: Gave a second gift within 12 months | channel's `second_gift_rate` | `second_gift_rate` | Conversion by channel | "31% of face-to-face recruits gave again." |
| Channels card "Not yet" | whole-cohort 12-month row unfinished | `pocore__cohort__age` | | "Not yet: donors recruited in 2026 haven't all reached 12 months." |
| Payback: New donors | donors recruited that year through the channel **with `acquisition_cost > 0`**; rows below `min_group_size` hidden | `pocore__channel__payback.new_donors` | Paid recruits | "Face to face, 2023: 410 new donors." |
| Cost per new donor | `sum(acquisition_cost) / new_donors`; cost = client's per-person cost, else the channel's fiscal-year spend / its new donors that year | `cost_per_new_donor` | Recruitment cost | "$180 per new donor." |
| Raised per donor, by month 3 / 6 / 12 / 24 | cumulative net eligible giving (one-time and monthly, refunds netted, **uncapped**) in months 1..k / `new_donors`; null until the last-recruited donor has reached month k | `raised_per_donor_3m` / `_6m` / `_12m` / `_24m` | How fast money comes back | "By month 12 each donor had given $95; by month 24, $190." |
| Paid back "in year N" | `ceil(payback_months / 12)`; `payback_months` = first finished month k with raised per donor ≥ cost per new donor | `payback_months` | Time to break even | "Raised per donor passed $180 in month 22: paid back in year 2." |
| Paid back "not within 5 years" / "not yet" | `payback_months` null and `months_finished = 60` / `< 60`; `months_finished` = last month every donor in the row has reached (max 60) | `payback_months`, `months_finished` | | "Telemarketing 2021: not within 5 years." |
| Monthly donors | individuals whose first recurring payment was in `cohort_year`, at `age_months = 1` (row "All monthly donors" + channel rows) | `pocore__cohort__age` / `__breakdown`, `cohort_type = 'first_recurring'`, `people_started` | Monthly recruitment volume | "480 monthly donors started in 2024." |
| Still giving at month 3 / 12 / 24 | `people_giving / people_observed` at `age_months = N`: made ≥ 1 recurring payment in that calendar month; "not yet" when `people_observed < people_started` | `survival_rate` | Monthly attrition by channel | "312 of 480 made a payment in month 12: 65% still giving." |

Note: the page's cap footnote ("each donor counted up to `revenue_cap`") is wrong for this tab: "Capped value"
here uses the cohort's 95th-percentile `cap_amount`, not `revenue_cap`.
Note: a donor whose first gift was a monthly payment only "gives again" with a one-time gift or a new plan, so
monthly starters pull `second_gift_rate` down.
Note: "still giving" is donor-level, not schedule-level (stop and restart = still giving), and quarterly or annual
payers look like gaps.

## Retain

| Measure (as labelled on the page) | Maths | Source | What it answers | Example |
|---|---|---|---|---|
| Monthly donors: Donors | starters in the calendar month of their first recurring payment | `pocore__cohort_month__age.people_started` | Cohort size | "64 donors started giving monthly in March 2025." |
| Monthly donors: cell M1, M2 … (and colour) | `people_giving / people_observed` at `age_months`; only finished months have rows, so `people_observed = people_started` | `survival_rate` | Are monthly donors staying, month by month | "Of 64 March 2025 starters, 47 made a payment in month 6: 73%." |
| One-time donors: Donors | individuals whose first-ever gift was in `cohort_year` and was one-time | `pocore__cohort__year.cohort_size` (`cohort_type = 'first_one_time'`) | Cohort size | "1,100 people made a first, one-time gift in 2022." |
| One-time donors: Y1, Y2 … (and colour) | `total_donors / cohort_size` at `years_since_acquisition` = 0, 1 …; total_donors = cohort members with any non-refund eligible gift that fiscal year (including monthly payments if they've since gone monthly) | `pct_of_cohort` | Do one-time donors come back each year | "Of 1,100 first-time one-time donors in 2022, 297 gave in 2023: Y2 = 27%." |
| One-time donors: blank | `is_partial_year` and Y2+ (the fiscal year isn't over) | `is_partial_year` | | "2026's Y1 column is blank for 2025 recruits." |

Note: RECIPES says "Blank = `is_partial_year`"; the template blanks only Y2 onward, so the current year's Y1 (always
100%) still shows.

## Test planning

**Your groups / This group** read `pocore__group` (one row per group at the latest month-end, on the group's own
`primary_kpi` and `outcome_window_days`: new 90, lapsed 180, others 365; sustainers measured on retained).
Baselines pool complete month-end anchors weighted by people: `sum(value * n) / sum(n)`.

| Measure (as labelled on the page) | Maths | Source | What it answers | Example |
|---|---|---|---|---|
| People now | people in the group at the latest month-end | `pocore__group.people_in_group` | Size of the opportunity | "8,400 lapsed donors today." |
| This time last year | pooled rate over complete anchors whose month is 11-13 months before `as_of`'s month; "not yet" if none | `rate_same_season` | Best guess at the control rate for a test started now (same season) | "Of the people in this group in Oct–Dec 2025, 6.2% gave within the next 180 days." |
| Most recent | pooled rate over the 3 most recent complete anchors | `rate_recent` | Today's normal | "Aug–Oct 2026: 4.8% gave within the next 180 days." |
| Plan with … | `planning_basis` = 'same_season' if `rate_same_season` exists, else 'recent' | `planning_basis` | Which baseline drives the test size | "Plan with 'this time last year'." |
| Worth of 1 more in 100 (ranks the table) | `people_in_group * 0.01 * revenue_per_extra_donor`; revenue_per_extra_donor = mean capped window revenue of people who achieved the KPI − mean of those who didn't (non-achievers' mean coalesced to 0), pooled over the recent anchors weighted by n | `value_per_point` | Where a 1-point improvement is worth the most | "8,400 × 0.01 × $62 = $5,208 for each extra 1 in 100 who gives." |
| Big enough to test | `detectable_lift / baseline_planning ≤ max_plausible_relative_lift` (0.5) at the default holdout (`summary_holdout_pct` 15) | `is_testable` | Could a test give a clear answer | "Detectable lift 2.1 pts on 6.2% = 33% relative ≤ 50%: yes." |
| ⚠ Unusual | `abs(rate_recent - rate_typical) / rate_typical > 0.25`, or max/min of the pooled anchors' rates > 2 (`rate_typical` = pooled over the last 12 complete anchors) | `is_unstable` | Something changed: don't trust one number | "Recent 4.8% vs typical 6.9%: flagged." |

Detectable lift (engine, `pocore_group__power.mde_abs_planning`, exposed as `detectable_lift`):
`test_z * sqrt(variance * (1/n_treatment + 1/n_holdout))`, with `n_holdout = n * h`, `n_treatment = n * (1 - h)`,
and variance pooled across anchors (`sum(n * (var + value^2)) / sum(n) - pooled_mean^2`, which for a rate is exactly
p(1 − p) of the pooled p). Example: 2.80 × sqrt(0.062 × 0.938 × (1/7,140 + 1/1,260)) = 0.021, i.e. 2.1 points.

**Try a different group** re-sums `pocore_export__insights_cube` in the browser for the ticked values. The cube
always measures **gave** at `insights.window_days` (default 180), on individuals who aren't deceased. Periods:
`now` = latest month-end; `recent` = the 3 latest month-ends whose window is complete; `same_season` = month-ends
11-13 months before the latest month-end, window complete. `people` in recent/same_season are person-months.

| Measure (as labelled on the page) | Maths (browser) | Source | What it answers | Example |
|---|---|---|---|---|
| People now | `sum(people)` where period = now | cube `people` | Size of the ticked population | "3,000 people now." |
| Gave within W days, this time last year | `sum(gave) / sum(people)`, period same_season | cube `gave`, `people` | Seasonal baseline | "10.0% gave within 180 days." |
| Gave within W days, recent months | the same, period recent | cube | Today's normal | "8.0%." |
| Worth of each extra donor | `sum(revenue_givers)/sum(gave) - sum(revenue_nongivers)/(sum(people) - sum(gave))`, period recent; revenue capped at `revenue_cap` | cube `revenue_givers`, `revenue_nongivers` | What one more giver has been worth | "$64,800/720 − $16,560/8,280 = $90 − $2 = $88." |
| Worth of 1 more in 100 | `people_now * 0.01 * worth of each extra donor` | browser | Size of a 1-point gain | "3,000 × 0.01 × $88 = $2,640." |
| Smallest change a test could prove | from p to p + `test_z * sqrt(p(1-p) * (1/(n(1-h)) + 1/(n*h)))`, p = same-season rate, else recent; n = people now; h = `insights.holdout_pct` / 100 (default 0.15); undefined at p = 0 or 1 | browser, `test_z` from `pocore_export__insights_settings` | Is the group big enough | "2.80 × sqrt(0.09 × (1/2,550 + 1/450)) = 4.3 pts: 10.0% to 14.3%." |
| Big enough to test | lift / p ≤ 0.5 | browser | | "4.3 / 10.0 = 43%: yes." |

Note: the builder's same-season months are counted back from the latest month-end; the engine counts back from
`as_of`'s month. They agree when `as_of` is a month-end and differ by one month otherwise (e.g. `as_of` 4 Dec 2026:
engine Nov 2025–Jan 2026, builder Oct–Dec 2025).
Note: the builder hard-codes 0.5 ("Big enough to test") and the unstable note says "more than 25%"; the engine uses
`max_plausible_relative_lift` and `baseline_instability_threshold` (same defaults) and also flags max/min > 2.
Note: "Worth of each extra donor" is null in the builder when everyone gave; the engine treats the non-givers' mean as 0.
Note: RECIPES has no recipe rows for "Your groups" / "This group" (listed as "to do in the export audit").

## Test results

Table `pocore__experiment`, one row per configured test. Outcomes use the same definitions as above, anchored on
each person's `assigned_date`: gifts in (assigned_date, assigned_date + window_days]. Rates are null until
`is_finished` (`result_date = max(assigned_date) + window_days ≤ as_of`, and both sides have people).

| Measure (as labelled on the page) | Maths | Source | What it answers | Example |
|---|---|---|---|---|
| What was tested | `experiment_label`; `measure` + `window_days` worded from `pocore_export__insights_measures` | config | | "Autumn reactivation mailing: gave within 90 days." |
| People: test / control | count of assignments per arm | `test_people` / `control_people` | Sample sizes | "20,000 / 2,000." |
| Test, Control | outcomes / people per arm | `test_rate`, `control_rate` | What each side did | "8.4% vs 6.9%." |
| Difference (hover: likely between) | `rate_difference = test_rate - control_rate`; low/high = difference ∓ z·se, z = z(1 − alpha/2) = 1.96, se = `sqrt(p(1-p)(1/test_people + 1/control_people))` with p = pooled rate of both sides | `rate_difference`, `difference_low`, `difference_high` | Size of the effect and its uncertainty | "+1.5 pts (likely between +0.2 and +2.8 pts)." |
| Did the test beat the control? | 'lift' if `difference_low > 0`; 'drop' if `difference_high < 0`; else 'no_difference'; 'not_finished' → "not yet (result_date)". Equivalent to a two-sided pooled z-test at alpha | `result` | Was the difference real | "p = 0.0826, se = 0.0065, margin 1.96 × 0.0065 = 1.27 pts; 1.5 − 1.27 = +0.2 > 0: Yes, it did better. With 9,000 / 1,000 and the same rates, margin 1.8 pts: No clear difference." |
| Extra giving | `(test_revenue_per_person - control_revenue_per_person) * test_people`; revenue = net eligible giving in the window, capped at `revenue_cap`; shown only when result is lift or drop | `extra_revenue` | What the treatment raised | "($14.20 − $12.10) × 20,000 = $42,000." |
| "Check this list": split | `abs(control_share - intended_control_pct/100) > split_tolerance` (0.03); `control_share = control_people / (test_people + control_people)` | `is_split_as_intended` | Was the list split as planned | "18.0% were in the control, not the 10% planned." |
| "Check this list": balance | `abs(test_gave_before_rate - control_gave_before_rate) > z·se` (same pooled formula); gave before = a qualifying gift in the 365 days up to and including `assigned_date` | `is_balanced` | Were the two sides alike beforehand | "Test 41% vs control 35% gave before the test." |

Note: the interval uses the pooled (null-hypothesis) se, so it is the z-test's margin rather than the usual unpooled
confidence interval; the yes/no is right, the interval is slightly off when the rates differ a lot.
Note: "Extra giving" is gated on the rate result, not on a test of revenue, and uses all window giving (not only
qualifying gifts).

## Certified-only (not on the page)

| Measure | Maths | Source | What it answers | Example |
|---|---|---|---|---|
| Dollar retention | `revenue_retained / last_year_revenue` | `pocore__year.dollar_retention` | Of every $1 last year's donors gave, how much the same people gave this year | "$2,005,000 / $2,250,000 = 89 cents per dollar." |
| Revenue from returning | giving by every status except New (includes Reactivated) | `pocore__year.revenue_returning` | | "$2,100,000 from non-new donors." |
| Status counts by cohort | New / Second year / Continuing / Reactivated / Reactivated - second year within a cohort; `revenue` = cohort's giving that year; also `cohort_type = 'first_gift'` (everyone) | `pocore__cohort__year` | Cohort curves incl. monthly starters | "2020 cohort, 2025: 140 continuing." |
| Value to date (uncapped) | first_gift: `revenue_to_date / people_observed`; first_recurring: sum over months 1..k of `revenue / people_observed` (recurring payments only) | `pocore__cohort__age.value_to_date`, `pocore__cohort_month__age.value_to_date` | Actual value per donor; gap to capped = a few big donors | "$112 uncapped vs $85 capped at 12 months." |
| Cap amount | 95th percentile of `given_to_date` (above) | `pocore__cohort__age.cap_amount` | Where the cap bit | "Capped at $400." |
| Return per $1 | `paid_value_to_date / cost_per_new_person` (paid donors only, uncapped) | `pocore__cohort__age.return_per_dollar` | Money back per $1 of recruitment | "$190 / $180 = $1.06 back per $1 by month 24." |
| Monthly revenue, LTV, payback for monthly cohorts | `revenue` (net recurring that month), `value_to_date`, `paid_*`, `cost_per_new_person` | `pocore__cohort__age` (`first_recurring`) | Recurring LTV per starter | "$310 per 2023 monthly starter by month 24." |
| Group rates by month | `gave_rate_<N>d`, `started_monthly_rate_<N>d`, `retained_rate_<N>d` = mean of the 0/1 outcome over people in the group at that month-end; counts `*_count_<N>d` = rate × n; pool months with `sum(count) / sum(people_in_group)` | `pocore__group__month` | Trend of a group's behaviour | "Jan 2025 lapsed: 610 of 9,100 gave within 180 days (6.7%)." |
| Revenue per person | `revenue_per_person_<N>d` (capped mean), `revenue_per_person_uncapped_<N>d` (actual) | `pocore__group__month` | Planning vs actual dollars | "$18 capped, $24 actual per person in 365 days." |
| Long run | `gave_count_730d`/`_1095d` and rate over `people_in_group`; `revenue_per_person_uncapped_730d`/`_1095d`; start from `is_fiscal_year_end` rows | `pocore__group__month` | Follow a group 2-3 years | "Of 5,000 active at FY2022 end, 3,100 gave within 3 years." |
| Flows | `people_entering` / `people_leaving` vs previous month-end | `pocore__group__month` | Group churn | "+420 / −380 in October." |
| Primary measure series | `primary_rate`, `primary_count`, `is_primary_complete`, `primary_rate_<N>d` | `pocore__group__month` | The group's own KPI without picking a column | |
| Typical rate, revenue per person recent | `rate_typical` (last 12 complete anchors), `revenue_per_person_recent` (recent capped mean on the primary window) | `pocore__group` | | "Typical 6.9%." |
| Test sizing at the default holdout | `detectable_lift`, `detectable_lift_relative`, `readable_by = as_of + window`, `extra_donors_at_detectable_lift = n × detectable_lift`, `value_of_detectable_lift = that × revenue_per_extra_donor` | `pocore__group` | A floor for test planning (shrinks with bigger holdouts; don't rank by it) | "8,400 × 0.021 = 176 extra donors × $62 = $10,900." |
| Test options | the same per window × holdout (10/15/20/30%): `people_held_out`, `people_treated`, `rate_recent/typical/same_season`, `detectable_lift`, `is_testable`, `readable_by` | `pocore__group__test_option` | Compare designs | "30% holdout: detects 1.6 pts, readable by 2 Jun 2027." |
| Test revenue per person | capped window revenue / people, per arm | `pocore__experiment.test_revenue_per_person`, `control_revenue_per_person` | | "$14.20 vs $12.10." |
| Trustworthy | `is_split_as_intended and is_balanced` | `pocore__experiment.is_trustworthy` | One flag for a fair test | |
| Roster fields | per person at the latest month-end: `lifecycle_stage`, `days_since_last_gift`, `gift_count_lifetime`, `net_giving_lifetime`, `net_giving_12m`, `is_recurring_active`, bands | `pocore__person__group` | Who to contact | |
| Person-year journey | `gave`, `amount_given`, `movement_status` (adds Lost / Not giving / Never given), `stage`, `stage_1y_ago` … | `pocore__person__year` | Sankey of stage movement | |
| Group terms | each unbroken stretch in a group: `joined_month_end`, `left_month_end` | `pocore__person__group__term` | How long people stay in a group | |
