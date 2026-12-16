# po_core: what it's for

**po_core shows a nonprofit where its next fundraising dollar does the most for long-term donor value.** It follows
every supporter along two giving tracks (monthly and one-time), through stages and value levels, and measures
how people move between them. If a request doesn't help a fundraiser decide where to put effort, it's out of
scope or later.

Status: agreed direction (2026-12-04). Design detail lives in DESIGN; this file is the frame every request is
checked against.

## The suite: eight sections

Every standard report belongs to one section, and each section answers one question.

| Section | The question |
|---|---|
| **Scoreboard** | How are we doing against the same point last year, and where did the money come from? |
| **Acquire** | Are we recruiting valuable donors, from the right channels, at a good return? |
| **Convert** | Do new donors give again, and do one-time donors become monthly? |
| **Retain** | Are donors staying, on both tracks? |
| **Upgrade** | Who is moving up in value, and who could? |
| **Reactivate** | Are lapsed donors coming back? |
| **Plan** | Where is improvement worth the most, and is a test worth running? Did it work? |
| **Act** | Exactly who should we contact? |

Sections are our map of the questions, not tab names. Supporter Insights names its tabs for what is on them:
Scoreboard, Acquire, Retain, Test planning (with "Try a different segment"), Test results (Plan and its readout).

## Three ideas

- **Attribute:** a fact about a person: track, stage, value level, acquisition channel, region, client fields.
- **Segment:** one of a handful (5-10) of strategic populations, defined and refined with the client and stable
  over time ("Mid-level donors", "Monthly donors recruited face to face"). Replaces groups, split groups and group
  sets in everything a client sees.

**Segment or rows in a view?** Would they want to see the whole suite through this lens, every month? Then it's
a segment. If they only want to compare its values side by side (each campaign, appeal, channel, region), it's
rows inside the views that need it (Acquire by recruiting channel, Scoreboard by appeal), never a segment.
Breakdowns become this: rows in a view.
- **Cohort:** people who started at the same time (first gift, first monthly payment). Membership never changes.

Value levels (major, mid-level, core) are an attribute: standard names, thresholds set per client.

## Segments, without time travel

Business users never choose "as of when". There are two kinds of segment:

| Kind | Built from | Offered in | Means |
|---|---|---|---|
| **Who they are** | what was fixed when they started (channel, recruiting campaign, first gift size) | every section | the same people everywhere |
| **Where they are now** | what changes (stage, value level, track) | Plan and Act only | as of the latest month-end |

The engine applies the timing. Anything else (a current segment's history, "people who were lapsed in 2023") is
analyst SQL or chat.

## Three levels of use

| Level | Who | What | Built on |
|---|---|---|---|
| 1. Standard suite | everyone | the eight sections, whole organisation | saved queries over the foundation (MetricFlow) |
| 2. Named segments | every client | the same sections filtered to one of 5-10 agreed segments | segment columns in the client's project, versioned (SPEC §6.7) |
| 3. Ad hoc | analysts | any question, in SQL or chat | the foundation and its semantic layer |

A filter worth seeing every month becomes a named segment. A one-off question is level 3.

## How it runs

```
client data -> munging + conform (per client: meaning)
            -> po_core run (same for everyone: maths and logic, all joins done once)
            -> finished tables -> the client's foundation + semantic layer (MetricFlow)
            -> standard dashboards (saved queries)
```

Every report should leave the client with one of two conclusions: **"I need to change something about my
programme"** or **"I need to fix my data"**. The analysis is automatic. We don't argue fundraising strategy with
stakeholders: the engine's definitions are the standard, and a disagreement with one is a proposal to change it
for every client.

**Where a fix goes.**
- **Conform** owns what the data means: what a channel is, which gifts are recurring, what spend includes. All
  cleanup and prework happens here, per client. When a number looks wrong, look here first.
- **The engine** is mechanics plus standard definitions (lapsed = 13+ months, how cost is allocated,
  value-level bands). Same for every client. It checks that the inputs are consistent with the contract and never
  interprets them. A definition that's wrong is a versioned change for every client, never a patch for one.
- **Dashboards** read saved queries only, so an analyst can rerun any number.

**Every foundation column says where it came from** (aim; see next design work 1).
- **Engine-defined** columns state their formula and logic in plain words.
- **As provided** columns (the client's own columns, channel values, custom segment rules and labels, spend) say "this is what
  your data said".
- Each column carries `meta: {origin: engine | provided}`, and engine columns also carry `formula`. A test fails
  the engine build when either is missing.

**Customisation is deliberately small:** a handful of custom segments (the named segments) and a few
settings with defaults (value-level thresholds, fiscal year start). Anything more is conform or ad hoc SQL. A segment is
one rule: no splits, no tiers (removed in engine v0.14.0). The only fixed split is recruiting channel in Acquire and
Retain.

## Inputs: what the suite needs

| Tier | Inputs | Turns on | When missing |
|---|---|---|---|
| 1 | people, gifts | the standard suite: every section | no report |
| 1 | recurring schedules, if there is a monthly programme | the monthly track (wedge, still giving, why they stopped) | monthly track off |
| 2 | acquisition channel | channel rows in Acquire and Retain | whole organisation only |
| 2 | spend (+ channel) | cost per new donor, money back per $1 | no cost numbers |
| 3 | client fields (their own conform columns), later engagement | custom segments, ad hoc SQL and chat | nothing |

Tier 3 never feeds an engine definition or a standard dashboard card.

**Engine contract checks.** These fail the build and point back to conform.

| Situation | Result |
|---|---|
| schedules given, recurring payments present | full suite |
| no schedules, no recurring payments | monthly track off |
| no schedules, recurring payments present | **fail**: send schedules or fix the gift flags |
| schedules given, no recurring payments | **fail**: the link is broken |
| a spend channel matches no donor's acquisition channel | **fail**: fix the channel mapping |

**Schedule contract** (ask only for what's reliable):
- **Required:** `schedule_id`, `person_id`, start date, frequency, status, end/cancel date.
- **Tier 3 pass-through:** cancel reason.
- **Not used for history:** the schedule's amount, since an upgrade overwrites it. Amount history comes from
  payments.

**Spend contract:**
- One row per month × channel (vendor optional), using the same channel names as people.
- Yearly totals may sit in any month of the fiscal year: allocation is by fiscal year.
- An optional `is_estimate` flag; the report then says "estimated cost".
- Spend should include everything it costs to recruit through the channel. Say so to the client; the engine
  can't detect a partial total.

**Data health is an output, not only a failure.** Contract violations fail the build. Softer problems go into a
data-health view shown with the report, so "fix my data" is something the client can see. Each check names the section or number it affects ("we can't
tell you whether face to face pays for itself: 30% of new donors have no channel"), so data problems show up as
gaps inside the insights, not as a separate hygiene list. Examples:
- recurring payments that look unlinked;
- a large share of new donors with no channel.

**Engagement (parked).** When it comes, it is tier 3 with three rules:
1. Signals are named by source with their data start date ("Opened an email, data since Mar 2024"), never
   blended into a score.
2. Signals are used in Plan and Act lists only, never in trends.
3. A client without the source has no such filter; nothing is shown as zero.

**History.** Derived state (stage, value level, track) is replayed from dated events, so it never needs
slowly-changing dimensions. Client fields that change need the interval lane, which can be added later without
changing anything downstream. Capture history that can't be rebuilt now: `dbt snapshot` the people and attribute
sources in each client project.

## The key

| Section | Question | Answered by | For | Status |
|---|---|---|---|---|
| Scoreboard | Up or down against the same point last year? | `donor_file_by_year` same-period metrics | board, fundraising lead | built |
| Scoreboard | Where did this year's money come from? | `donor_movement_by_year` dollar bridge | board, fundraising lead | built |
| Acquire | What is a new donor worth over 1-3 years? | `new_donor_value_by_age` | fundraising lead | built |
| Acquire | Which channels bring the most valuable donors, at what return? | `new_donor_value_by_age_and_channel`, `channel_payback` | fundraising lead | built |
| Convert | Do new donors give a second time? | `second_gift_rate`; new-donor segment | fundraising lead | built |
| Convert | Do one-time donors become monthly? | `started_monthly` measure | fundraising lead | partial |
| Retain | Are monthly donors staying? | `monthly_donor_retention` | fundraising lead | built |
| Retain | Are one-time donors coming back each year? | `one_time_donors_by_cohort_year` | fundraising lead | built |
| Upgrade | Who is major or mid-level, and who's moving? | value levels | fundraising lead, gift officer | gap |
| Upgrade | Who could be major? | scores input | gift officer | later |
| Reactivate | Are lapsed donors coming back? | lapsed segments, stage tenure | fundraising lead | built |
| Plan | Where is a point of improvement worth most? Is a test worth running? | `foundation__entity__segment` (saved query `segment_planning`) | fundraising lead | built |
| Plan | Did the test work? | `experiment_results` (`pocore__entity__experiment`) | fundraising lead | built |
| Act | Who exactly should we contact? | a segment's column at the latest month-end, joined to `foundation__entity__person` (no roster table) | gift officer, fundraising staff | built (a query) |

## Not in scope (for now)

Campaign attribution, event management, budgeting, finance reconciliation, building predictive models (the engine
accepts scores as an input; it doesn't make them).

## Next design work, in order

1. Origin and formula meta on every foundation column, with the test (above), so everything after is born
   explainable.
2. Contract checks and the data-health view.
3. Recurring schedules input: the first interval-lane source.
4. Value levels and track as attributes (track is currently a stage, which mixes the two). This fills Upgrade
   and gives the programme views (monthly, mid-level, major, core).
5. ~~Segment tables for the sections.~~ Superseded 2026-12-14: segments are true / false columns, and a "who they
   are" segment is a person column (`client_people`), so every saved query that reaches the person can filter or
   group by it (SPEC §6.7).
6. One-time to monthly conversion.
7. Experiment readout: built in v0.18.0 (ahead of order), test / control since v0.19.0. Still to do: did control
   people get the test treatment anyway (needs contact history).
8. Conform once per source CRM, not per client.
