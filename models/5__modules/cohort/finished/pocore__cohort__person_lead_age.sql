{#
  pocore__cohort__person_lead_age — ONE ROW PER LEAD x AGE (months since they signed up).
  Lead-to-donor conversion (PO Benchmarks): of the people who signed up in a year, how many gave within
  12, 24, 60 months? Built like pocore__cohort__person_donor_age, counted from the sign-up date instead of the first gift.

  A LEAD is an individual who was in the file before giving: a created date, and no gift on or before it
  (never gave, or first gave later). People whose first gift is on or before their created date arrived as
  donors and are not leads (pocore__cohort__person_acquisition.time_to_first_gift_band shows how many: when most
  donors are "Same day", the created date is the day a gift was entered, and this table covers few people).

    created_date      the person's created date (people.created_at): the sign-up
    signup_year       fiscal year of created_date
    age_months        3, 6, 12, 24, 36 or 60 (fixed: the benchmark reports 12, 24 and 60)
    window_end        created_date + age_months: the window is [created_date, window_end)
    first_gift_date   their first gift (pocore__cohort__person_acquisition), null if they never gave
    converted         the first gift falls inside the window
    is_observed       the whole window has happened (its last day is on or before as_of)
    has_gift_history  signed up on or after the earliest first gift in the data. False = signed up before the gift
                      history starts: a gift they made before then isn't in the data, so their conversion is
                      unknown (report conversion with has_gift_history = true)

  Every lead gets a row for every age, observed or not, so a sign-up year's size is the same at every age.
  Individuals only, like every cohort table. Who the lead is (channel, region): the person entity.
#}

{%- set ages = [3, 6, 12, 24, 36, 60] -%}

with

pocore__entity__person as (select * from {{ ref('pocore__entity__person') }}),

pocore__cohort__person_acquisition as (select * from {{ ref('pocore__cohort__person_acquisition') }}),

-- The earliest first gift in the data: the gift history starts here.
gift_history as (

    select min(first_gift_date) as history_start
    from pocore__cohort__person_acquisition

),

-- One row per lead: created before any gift (or never gave).
leads as (

    select
        pocore__entity__person.person_id,
        pocore__entity__person.created_at                                    as created_date,
        pocore__cohort__person_acquisition.first_gift_date
    from pocore__entity__person
    left join pocore__cohort__person_acquisition
        on pocore__cohort__person_acquisition.person_id = pocore__entity__person.person_id
    where pocore__entity__person.person_type = 'individual'
      and pocore__entity__person.created_at is not null
      and (pocore__cohort__person_acquisition.first_gift_date is null
           or pocore__cohort__person_acquisition.first_gift_date > pocore__entity__person.created_at)

),

-- One row per age.
ages as (

    {%- for age in ages %}
    select cast({{ age }} as {{ dbt.type_int() }}) as age_months
    {%- if not loop.last %}
    union all
    {%- endif %}
    {%- endfor %}

),

-- Every lead x every age, with the window's exclusive end date: [created_date, window_end).
lead_ages as (

    select
        leads.person_id,
        leads.created_date,
        leads.first_gift_date,
        ages.age_months,
        cast({{ dbt.dateadd('month', 'ages.age_months', 'leads.created_date') }} as date) as window_end,
        coalesce(leads.created_date >= gift_history.history_start, false)                 as has_gift_history
    from leads
    cross join ages
    cross join gift_history

)

select
    lead_ages.person_id,
    lead_ages.created_date,
    {{ pocore_helpers__fiscal_year('lead_ages.created_date') }}                                  as signup_year,
    lead_ages.age_months,
    lead_ages.window_end,
    lead_ages.first_gift_date,
    coalesce(lead_ages.first_gift_date < lead_ages.window_end, false)                          as converted,
    -- observed = the window's last day (window_end - 1) is on or before as_of,
    -- written as window_end <= as_of + 1 day (as pocore__cohort__person_donor_age)
    lead_ages.window_end
        <= cast({{ dbt.dateadd('day', 1, pocore_client_config__as_of_date()) }} as date)       as is_observed,
    lead_ages.has_gift_history
from lead_ages
