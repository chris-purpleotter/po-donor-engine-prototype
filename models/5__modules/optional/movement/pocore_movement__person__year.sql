{#- Always built, whatever the module switch says: the switch turns off only the module's summary tables (DESIGN_foundation_semantic.md, step 2: dbt v2 can't build a project whose metrics sit on a switched-off semantic model). -#}
{#
  pocore_movement__person__year — each donor's status in each (fiscal) year they gave.
  One row per donor x giving_year (years with at least one positive KPI-eligible gift).

  Status (statuses add up to all donors who gave that year):
    New                         first gift ever, or 5+ years since the previous gift
    Second year                 new last year, gave again this year
    Continuing                  gave this year and the two years before
    Reactivated                 previous gift 2-4 years ago
    Reactivated - second year   reactivated last year, gave again this year

  Individuals only (consistent with groups). Deceased donors ARE included: they gave
  in those years, and dropping them would rewrite history.

  Same period (v0.12.0): amount_given_same_period / gave_same_period cover only gifts up to the
  as_of date's point in that fiscal year (e.g. Jan 1 - Nov 30 in every year when as_of is Nov 30),
  so a year in progress can be compared with the same stretch of earlier years.

  How the status is worked out: for each giving year, look back at the person's previous giving year
  (prev_year) and the one before that (prev_prev_year), counting only years they gave. The gap
  between giving years decides this year's status; when they also gave last year, the gap before
  LAST year decides whether this is a second year (after New or Reactivated) or Continuing.

  Inputs: pocore_foundation__gift, pocore_foundation__person. Read by pocore__person__year,
  pocore__year and pocore__cohort__year.
#}

with

pocore_foundation__gift as (select * from {{ ref('pocore_foundation__gift') }}),

pocore_foundation__person as (select * from {{ ref('pocore_foundation__person') }}),

-- KPI-eligible gifts and refunds of individuals, up to as_of.
gifts as (

    select
        pocore_foundation__gift.person_id,
        pocore_foundation__gift.gift_date,
        pocore_foundation__gift.amount,
        pocore_foundation__gift.is_refund
    from pocore_foundation__gift
    inner join pocore_foundation__person
        on pocore_foundation__person.person_id = pocore_foundation__gift.person_id
    where pocore_foundation__gift.is_kpi_eligible
      and pocore_foundation__person.person_type = 'individual'
      and pocore_foundation__gift.gift_date <= {{ pocore_client_config__as_of_date() }}

),

-- giving_year: the gift's fiscal year.
-- same_period_end_date: as_of moved into the gift's fiscal year, i.e. as_of shifted by
-- (gift's fiscal year - as_of's fiscal year) years (as_of itself in the current year; a Feb 29
-- as_of becomes Feb 28 in other years). Gifts on or before it are "the same period".
dated_gifts as (

    select
        gifts.*,
        {{ pocore_helpers__fiscal_year('gifts.gift_date') }}      as giving_year,
        cast({{ dbt.dateadd('year',
                 '(' ~ pocore_helpers__fiscal_year('gifts.gift_date') ~ ' - ' ~ pocore_helpers__fiscal_year(pocore_client_config__as_of_date()) ~ ')',
                 pocore_client_config__as_of_date()) }} as date)  as same_period_end_date
    from gifts

),

-- One row per person x fiscal year they gave in.
donor_years as (

    select
        person_id,
        giving_year,
        count(case when not is_refund then 1 end)                                   as gifts,
        sum(amount)                                                                 as amount_given,
        -- v0.12.0: the same giving up to the same point of the year as as_of
        coalesce(sum(case when gift_date <= same_period_end_date then amount end), 0) as amount_given_same_period,
        count(case when not is_refund and gift_date <= same_period_end_date then 1 end) > 0 as gave_same_period
    from dated_gifts
    group by person_id, giving_year
    -- a year counts as "gave" only with at least one real (non-refund) gift
    having count(case when not is_refund then 1 end) > 0

),

-- Each giving year with the person's previous two GIVING years (not calendar years: gaps are skipped).
lagged as (

    select
        *,
        lag(giving_year, 1) over (partition by person_id order by giving_year) as prev_year,
        lag(giving_year, 2) over (partition by person_id order by giving_year) as prev_prev_year
    from donor_years

)

select
    person_id,
    giving_year,
    -- the donor's acquisition cohort: year of their FIRST-EVER gift (never changes,
    -- even if they later count as 'New' again after a 5+ year gap)
    min(giving_year) over (partition by person_id)                   as cohort_year,
    gifts,
    amount_given,
    amount_given_same_period,
    gave_same_period,
    prev_year                                                       as previous_giving_year,
    -- gap = years between this giving year and the previous one (1 = gave last year too)
    case
        when prev_year is null or giving_year - prev_year >= 5            then 'New'
        when giving_year - prev_year between 2 and 4                      then 'Reactivated'
        -- gave last year too: what was last year's status?
        when prev_prev_year is null or prev_year - prev_prev_year >= 5    then 'Second year'
        when prev_year - prev_prev_year between 2 and 4                   then 'Reactivated - second year'
        else 'Continuing'
    end                                                             as donor_status,
    case when giving_year - prev_year between 2 and 4
         then giving_year - prev_year end                           as years_lapsed_before_reactivation
from lagged
