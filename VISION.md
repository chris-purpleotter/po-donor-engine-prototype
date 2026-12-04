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
| **Plan** | Where is improvement worth the most, and is a test worth running? |
| **Act** | Exactly who should we contact? |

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
| 1. Standard suite | everyone | the eight sections, whole organisation | certified tables |
| 2. Named segments | every client | the same sections filtered to one of 5-10 agreed segments | segment rules in client config, versioned |
| 3. Ad hoc | analysts | any question, in SQL or chat | certified tables |

A filter worth seeing every month becomes a named segment. A one-off question is level 3.

## The key

| Section | Question | Answered by | For | Status |
|---|---|---|---|---|
| Scoreboard | Up or down against the same point last year? | `pocore__year` same-period columns | board, fundraising lead | built |
| Scoreboard | Where did this year's money come from? | `pocore__year` dollar bridge | board, fundraising lead | built |
| Acquire | What is a new donor worth over 1-3 years? | `pocore__cohort__age` (first_gift) | fundraising lead | built |
| Acquire | Which channels bring the most valuable donors, at what return? | `pocore__cohort__age__breakdown` | fundraising lead | built |
| Convert | Do new donors give a second time? | `second_gift_rate`; new-donor group | fundraising lead | built |
| Convert | Do one-time donors become monthly? | `started_monthly` measure | fundraising lead | partial |
| Retain | Are monthly donors staying? | `pocore__cohort_month__age` | fundraising lead | built |
| Retain | Are one-time donors coming back each year? | `pocore__year`, `pocore__cohort__year` | fundraising lead | built |
| Retain | How does a group do over 1-3 years? | `pocore__group__month` long-run columns | fundraising lead | built |
| Upgrade | Who is major or mid-level, and who's moving? | value levels | fundraising lead, gift officer | gap |
| Upgrade | Who could be major? | scores input | gift officer | later |
| Reactivate | Are lapsed donors coming back? | lapsed groups | fundraising lead | built |
| Plan | Where is a point of improvement worth most? Is a test worth running? | `pocore__group`, `pocore__group__test_option` | fundraising lead | built |
| Plan | Did the test work? | experiment readout (DESIGN §9.6) | fundraising lead | later |
| Act | Who exactly should we contact? | `pocore__person__group` | gift officer, fundraising staff | built |

## Not in scope (for now)

Campaign attribution, event management, budgeting, finance reconciliation, building predictive models (the engine
accepts scores as an input; it doesn't make them).

## Next design work, in order

1. Value levels and track as attributes (track is currently a stage, which mixes the two).
2. Segment tables for the sections, keeping DESIGN rule 10 (at most three grain levels) by splitting tables by
   kind, e.g. first-gift and monthly-donor cohort tables, so a segment fits as the third level.
3. One-time to monthly conversion.
4. Experiment readout.
5. Conform once per source CRM, not per client.
