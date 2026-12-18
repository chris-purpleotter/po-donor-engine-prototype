{#- Always built: the movement module has no switch. -#}
{#
  One row per individual x fiscal year, from the year they first appear (created or first gift, whichever
  is earlier) to the current year. Deceased people are kept.

  movement_status in a year they gave (at least one non-refund gift), by years since their previous giving year:
    none or 5+ = New; 2-4 = Reactivated; 1 = decided by the gap before last year's gift:
      none or 5+ = Second year; 2-4 = Reactivated - second year; 1 = Continuing.
  In a year they didn't give: gave last year = Lost; gave in an earlier year = Not giving; never = Never given.
  donor_group, in a year they gave: New; Came back (Reactivated); Returning (gave last year too).
  gave_every_year_since_first_gift: gave this year and in every fiscal year since their first gift (false otherwise,
  including a year they didn't give).
  bridge_step, the dollar bridge from last year's revenue to this year's (amount_given - last_year_amount_given
  summed by step is exactly the change): up / same / down / stopped for last year's donors (giving_change), new,
  came_back; other for a refund outside a giving year (no gift either year, amount changed); else null.
  fiscal_year_label: the year as a report shows it, "2027 so far" for the year in progress.
#}

with

pocore__event__gift as (select * from {{ ref('pocore__event__gift') }}),

pocore__entity__person as (select * from {{ ref('pocore__entity__person') }}),

pocore__snapshot__person_month_end as (select * from {{ ref('pocore__snapshot__person_month_end') }}),

pocore__entity__date as (select * from {{ ref('pocore__entity__date') }}),

-- The date table ends at as_of, so the current year ends at as_of.
fiscal_year_ends as (
    select fiscal_year, max(date_day) as fiscal_year_end_date
    from pocore__entity__date
    group by fiscal_year
),

people as (

    select person_id, created_at
    from pocore__entity__person
    where person_type = 'individual'

),

-- same_period_end_date: as_of moved into the gift's fiscal year (a Feb 29 as_of becomes Feb 28 in other years).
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

-- prev_year / prev_prev_year are previous GIVING years, not calendar years.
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

-- Refund-only years are not giving years, but the refunds still count in amount_given.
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

-- generate_series(200): supports up to 200 years of history.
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
        -- no gaps in person_years, so the previous row is last year
        lag(coalesce(giving.amount_given, refund_only_years.amount_given, 0)) over (
            partition by person_years.person_id order by person_years.fiscal_year)   as last_year_amount_given,
        lag(coalesce(giving.donor_status = 'New', false)) over (
            partition by person_years.person_id order by person_years.fiscal_year)   as last_year_was_new,
        lag(coalesce(giving.amount_given_same_period, refund_only_years.amount_given_same_period, 0)) over (
            partition by person_years.person_id order by person_years.fiscal_year)   as last_year_amount_given_same_period,
        lag(coalesce(giving.gave_same_period, false)) over (
            partition by person_years.person_id order by person_years.fiscal_year)   as last_year_gave_same_period,
        -- across everyone, not per person
        min(person_years.cohort_year) over ()                                        as first_giving_year,
        sum(case when giving.person_id is not null then 1 else 0 end) over (
            partition by person_years.person_id order by person_years.fiscal_year
            rows between unbounded preceding and current row)                   as giving_years_to_date,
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
    {{ dbt.concat(["cast(with_giving.fiscal_year as " ~ dbt.type_string() ~ ")",
                   "case when with_giving.is_partial_year then ' so far' else '' end"]) }} as fiscal_year_label,
    with_giving.cohort_year,
    with_giving.fiscal_year - with_giving.cohort_year                           as years_since_first_gift,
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
    case
        when with_giving.gave                                       then with_giving.donor_status
        when with_giving.last_gave_year_before = with_giving.fiscal_year - 1  then 'Lost'
        when with_giving.last_gave_year_before is not null          then 'Not giving'
        else 'Never given'
    end                                                                         as movement_status,
    case
        when not with_giving.gave                                   then null
        when with_giving.donor_status = 'New'                       then 'New'
        when with_giving.donor_status = 'Reactivated'               then 'Came back'
        else 'Returning'
    end                                                                         as donor_group,
    coalesce(with_giving.gave
             and with_giving.giving_years_to_date = with_giving.fiscal_year - with_giving.cohort_year + 1, false)
                                                                                as gave_every_year_since_first_gift,
    case
        when with_giving.last_gave_year_before = with_giving.fiscal_year - 1 then
            case
                when not with_giving.gave                                           then 'stopped'
                when with_giving.amount_given > with_giving.last_year_amount_given  then 'up'
                when with_giving.amount_given = with_giving.last_year_amount_given  then 'same'
                else 'down'
            end
    end                                                                         as giving_change,
    case
        when with_giving.last_gave_year_before = with_giving.fiscal_year - 1 then
            case
                when not with_giving.gave                                           then 'stopped'
                when with_giving.amount_given > with_giving.last_year_amount_given  then 'up'
                when with_giving.amount_given = with_giving.last_year_amount_given  then 'same'
                else 'down'
            end
        when with_giving.gave and with_giving.donor_status = 'New'  then 'new'
        when with_giving.gave                                       then 'came_back'
        when with_giving.amount_given <> coalesce(with_giving.last_year_amount_given, 0) then 'other'
    end                                                                         as bridge_step,
    -- 1 / the year's new donors on each new donor's row: summed over any group, the group's share of the year's
    -- new donors (the shares of all groups add up to 1)
    case when with_giving.gave and with_giving.donor_status = 'New' then
        cast(1 as {{ dbt.type_float() }}) / count(case when with_giving.gave and with_giving.donor_status = 'New' then 1 end)
            over (partition by with_giving.fiscal_year)
    end                                                                         as new_donor_share_of_year,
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
-- month-end N years back, via the first of the month so Feb 28 2025 maps to Feb 29 2024 (a month-end)
left join stages as stages_{{ n }}y_ago
    on  stages_{{ n }}y_ago.person_id = with_giving.person_id
    and stages_{{ n }}y_ago.month_end_date = cast({{ dbt.dateadd('day', -1,
            dbt.dateadd('month', 1 - 12 * n, dbt.date_trunc('month', 'year_dates.stage_date'))) }} as date)
{%- endfor %}
