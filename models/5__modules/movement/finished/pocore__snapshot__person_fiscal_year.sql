{#- Always built, whatever the module switch says: the switch turns off only the module's summary tables (DESIGN_foundation_semantic.md, step 2: dbt v2 can't build a project whose metrics sit on a switched-off semantic model). -#}
{#
  pocore__snapshot__person_fiscal_year — ONE ROW PER PERSON x FISCAL YEAR (the donor JOURNEY), from the fiscal year the person
  first appears (created or first gift, whichever is earlier) to the current fiscal year.
  Individuals only; deceased people
  are kept, because they gave in those years.

  What happened in each person's year, and where they were on their journey:
    gave / gifts / amount_given   that year's KPI-eligible giving (SUMMABLE across years and people);
                                  amount_given is net of every refund dated that year, even in a year
                                  with no gift, so it ties to eligible_gift_amount by fiscal year
    last_year_*                   the person's own previous year (null in their first year):
                                  amount_given (for the dollar bridge: upgrade / downgrade / lost),
                                  was_new, and the same-period columns
    gave_same_period / amount_given_same_period
                                  that year's giving up to same_period_end_date (as_of moved into
                                  the year), to compare a year in progress with the same point
                                  last year
    giving_change                 for people who gave last year: up / same / down (gave this year,
                                  more / the same / less than last year) or stopped (Lost). Null
                                  for everyone else. Revenue minus last year's revenue, split by
                                  it, is the dollar bridge.
    has_full_history              5+ years of giving data before this year (New / Reactivated
                                  are over-counted in the first years of any dataset)
    movement_status               New / Second year / Continuing / Reactivated /
                                  Reactivated - second year (they gave), Lost (gave last year,
                                  not this year), Not giving (gave before, not last year or
                                  this year), Never given (no gift yet)
    stage                         lifecycle stage at stage_date: the fiscal year's last month-end
                                  (for the current year: the latest month-end)
    stage_1y_ago / _2y_ago / _3y_ago   the stage 12 / 24 / 36 months before stage_date
                                  (null before the snapshot history starts)

  The donor journey (Sankey): filter ONE fiscal_year and count people by stage_1y_ago -> stage.
  Clicking a flow gives the people behind it.

  How a year they gave gets its status: look back at the person's previous giving year (prev_year) and the one
  before that (prev_prev_year), counting only years they gave (at least one real, non-refund gift). The gap between
  giving years decides this year's status (1 = gave last year too; 2-4 = Reactivated; 5+ or none = New); when they
  also gave last year, the gap before LAST year decides Second year (after New), Reactivated - second year (after
  Reactivated) or Continuing.

  Inputs: pocore__event__gift, pocore__entity__person, pocore__snapshot__person_month_end (lifecycle stage at each month-end), pocore__entity__date.
#}

with

pocore__event__gift as (select * from {{ ref('pocore__event__gift') }}),

pocore__entity__person as (select * from {{ ref('pocore__entity__person') }}),

pocore__snapshot__person_month_end as (select * from {{ ref('pocore__snapshot__person_month_end') }}),

pocore__entity__date as (select * from {{ ref('pocore__entity__date') }}),

-- Each fiscal year's last day, or as_of for the year in progress (the date table ends at as_of):
-- the table's time in MetricFlow, so its metrics land in their own metric_time__fiscal_year.
fiscal_year_ends as (
    select fiscal_year, max(date_day) as fiscal_year_end_date
    from pocore__entity__date
    group by fiscal_year
),

-- Individuals (who they are: the person entity).
people as (

    select person_id, created_at
    from pocore__entity__person
    where person_type = 'individual'

),

-- Their KPI-eligible gifts and refunds, with the gift's fiscal year and same_period_end_date: as_of moved into that
-- fiscal year (as_of itself in the current year; a Feb 29 as_of becomes Feb 28 in other years).
gifts as (

    select
        pocore__event__gift.person_id,
        pocore__event__gift.gift_date,
        pocore__event__gift.amount,
        pocore__event__gift.is_refund,
        {{ pocore_helpers__fiscal_year('pocore__event__gift.gift_date') }}      as fiscal_year,
        cast({{ dbt.dateadd('year',
                 '(' ~ pocore_helpers__fiscal_year('pocore__event__gift.gift_date') ~ ' - ' ~ pocore_helpers__fiscal_year(pocore_client_config__as_of_date()) ~ ')',
                 pocore_client_config__as_of_date()) }} as date)          as same_period_end_date
    from pocore__event__gift
    inner join people
        on people.person_id = pocore__event__gift.person_id
    where pocore__event__gift.is_kpi_eligible

),

-- One row per person x fiscal year they gave in (at least one real, non-refund gift), with the person's previous two
-- GIVING years (not calendar years: gaps are skipped).
giving_years as (

    select
        person_id,
        fiscal_year,
        count(case when not is_refund then 1 end)                                       as gifts,
        sum(amount)                                                                     as amount_given,
        coalesce(sum(case when gift_date <= same_period_end_date then amount end), 0)   as amount_given_same_period,
        count(case when not is_refund and gift_date <= same_period_end_date then 1 end) > 0 as gave_same_period,
        lag(fiscal_year, 1) over (partition by person_id order by fiscal_year)          as prev_year,
        lag(fiscal_year, 2) over (partition by person_id order by fiscal_year)          as prev_prev_year
    from gifts
    group by person_id, fiscal_year
    having count(case when not is_refund then 1 end) > 0

),

-- Years with refunds but no real gift (a refund landing after the year it refunds): not a giving year,
-- but the money still counts, so amount_given ties to the gift metrics (eligible_gift_amount).
refund_only_years as (

    select
        person_id,
        fiscal_year,
        sum(amount)                                                                     as amount_given,
        coalesce(sum(case when gift_date <= same_period_end_date then amount end), 0)   as amount_given_same_period
    from gifts
    group by person_id, fiscal_year
    having count(case when not is_refund then 1 end) = 0

),

-- The years each person gave, with their donor_status in that year (rules in the header).
giving as (

    select
        person_id,
        fiscal_year,
        gifts,
        amount_given,
        amount_given_same_period,
        gave_same_period,
        case
            when prev_year is null or fiscal_year - prev_year >= 5            then 'New'
            when fiscal_year - prev_year between 2 and 4                      then 'Reactivated'
            when prev_prev_year is null or prev_year - prev_prev_year >= 5    then 'Second year'
            when prev_year - prev_prev_year between 2 and 4                   then 'Reactivated - second year'
            else 'Continuing'
        end                                                                     as donor_status
    from giving_years

),

bounds as (
    select {{ pocore_helpers__fiscal_year(pocore_client_config__as_of_date()) }} as current_year
),

-- Each person's first fiscal year on the journey: the earlier of their created year and first gift
-- year. cohort_year = the first gift year (null if they never gave).
starts as (

    select
        people.person_id,
        case when first_gift_years.first_gift_year is not null
                  and first_gift_years.first_gift_year < {{ pocore_helpers__fiscal_year('people.created_at') }}
             then first_gift_years.first_gift_year
             else {{ pocore_helpers__fiscal_year('people.created_at') }} end              as start_year,
        first_gift_years.first_gift_year                                                   as cohort_year
    from people
    left join (
        select person_id, min(fiscal_year) as first_gift_year
        from giving
        group by person_id
    ) as first_gift_years on first_gift_years.person_id = people.person_id

),

-- Every person x every fiscal year from their start to now (the series allows up to 200 years).
person_years as (

    select
        starts.person_id,
        starts.cohort_year,
        cast(starts.start_year + (series.generated_number - 1) as {{ dbt.type_int() }}) as fiscal_year,
        bounds.current_year
    from starts
    cross join ({{ dbt.generate_series(200) }}) as series
    cross join bounds
    where starts.start_year + (series.generated_number - 1) <= bounds.current_year

),

-- The month-end that represents each fiscal year: its last month-end in the snapshot history.
year_dates as (

    select {{ pocore_helpers__fiscal_year('month_end_date') }} as fiscal_year, max(month_end_date) as stage_date
    from (select distinct month_end_date from pocore__snapshot__person_month_end) as month_ends
    group by {{ pocore_helpers__fiscal_year('month_end_date') }}

),

stages as (

    select person_id, month_end_date, lifecycle_stage
    from pocore__snapshot__person_month_end

),

with_giving as (

    select
        person_years.person_id,
        person_years.fiscal_year,
        person_years.cohort_year,
        giving.donor_status,
        coalesce(giving.gifts, 0)                                                    as gifts,
        coalesce(giving.amount_given, refund_only_years.amount_given, 0)             as amount_given,
        (giving.person_id is not null)                                               as gave,
        coalesce(giving.amount_given_same_period, refund_only_years.amount_given_same_period, 0) as amount_given_same_period,
        coalesce(giving.gave_same_period, false)                                     as gave_same_period,
        -- every person has a row in every year from their start, so the previous row is last year
        lag(coalesce(giving.amount_given, refund_only_years.amount_given, 0)) over (
            partition by person_years.person_id order by person_years.fiscal_year)   as last_year_amount_given,
        lag(coalesce(giving.donor_status = 'New', false)) over (
            partition by person_years.person_id order by person_years.fiscal_year)   as last_year_was_new,
        lag(coalesce(giving.amount_given_same_period, refund_only_years.amount_given_same_period, 0)) over (
            partition by person_years.person_id order by person_years.fiscal_year)   as last_year_amount_given_same_period,
        lag(coalesce(giving.gave_same_period, false)) over (
            partition by person_years.person_id order by person_years.fiscal_year)   as last_year_gave_same_period,
        -- the first year anyone gave, for has_full_history
        min(person_years.cohort_year) over ()                                        as first_giving_year,
        -- the latest year they gave BEFORE this one (null = never gave before): decides Lost vs
        -- Not giving vs Never given in the years they didn't give
        max(case when giving.person_id is not null then person_years.fiscal_year end) over (
            partition by person_years.person_id order by person_years.fiscal_year
            rows between unbounded preceding and 1 preceding)                   as last_gave_year_before,
        (person_years.fiscal_year = person_years.current_year)                                      as is_partial_year
    from person_years
    left join giving
        on  giving.person_id   = person_years.person_id
        and giving.fiscal_year = person_years.fiscal_year
    left join refund_only_years
        on  refund_only_years.person_id   = person_years.person_id
        and refund_only_years.fiscal_year = person_years.fiscal_year

)

select
    with_giving.person_id,
    with_giving.fiscal_year,
    with_giving.cohort_year,
    with_giving.gave,
    with_giving.gifts,
    with_giving.amount_given,
    with_giving.last_year_amount_given,
    with_giving.last_year_was_new,
    with_giving.last_year_amount_given_same_period,
    with_giving.last_year_gave_same_period,
    with_giving.gave_same_period,
    with_giving.amount_given_same_period,
    cast({{ dbt.dateadd('year', '(with_giving.fiscal_year - bounds.current_year)', pocore_client_config__as_of_date()) }} as date) as same_period_end_date,
    (with_giving.fiscal_year - with_giving.first_giving_year >= 5)             as has_full_history,
    -- gave this year: the yearly status. Otherwise: gave last year -> Lost; gave some earlier year
    -- -> Not giving; never gave -> Never given
    case
        when with_giving.gave                                       then with_giving.donor_status
        when with_giving.last_gave_year_before = with_giving.fiscal_year - 1  then 'Lost'
        when with_giving.last_gave_year_before is not null          then 'Not giving'
        else 'Never given'
    end                                                                         as movement_status,
    case
        when with_giving.last_gave_year_before = with_giving.fiscal_year - 1 then
            case
                when not with_giving.gave                                           then 'stopped'
                when with_giving.amount_given > with_giving.last_year_amount_given  then 'up'
                when with_giving.amount_given = with_giving.last_year_amount_given  then 'same'
                else 'down'
            end
    end                                                                         as giving_change,
    fiscal_year_ends.fiscal_year_end_date,
    year_dates.stage_date,
    stages_now.lifecycle_stage                                                  as stage,
    stages_1y_ago.lifecycle_stage                                             as stage_1y_ago,
    stages_2y_ago.lifecycle_stage                                             as stage_2y_ago,
    stages_3y_ago.lifecycle_stage                                             as stage_3y_ago,
    with_giving.is_partial_year
from with_giving
cross join bounds
inner join fiscal_year_ends
    on fiscal_year_ends.fiscal_year = with_giving.fiscal_year
left join year_dates
    on year_dates.fiscal_year = with_giving.fiscal_year
left join stages as stages_now
    on stages_now.person_id = with_giving.person_id and stages_now.month_end_date = year_dates.stage_date
{%- for n in [1, 2, 3] %}
-- the month-end N years before stage_date: first day of stage_date's month, moved 12N - 1 months
-- back, minus one day. Done via the first of the month so Feb 28 2025 maps to Feb 29 2024 (a
-- plain dateadd of 12N months would give Feb 28 2024, which is not a month-end)
left join stages as stages_{{ n }}y_ago
    on  stages_{{ n }}y_ago.person_id = with_giving.person_id
    and stages_{{ n }}y_ago.month_end_date = cast({{ dbt.dateadd('day', -1,
            dbt.dateadd('month', 1 - 12 * n, dbt.date_trunc('month', 'year_dates.stage_date'))) }} as date)
{%- endfor %}
