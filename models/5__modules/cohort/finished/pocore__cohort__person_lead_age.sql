{#
  One row per lead x age (months since sign-up): did they make a first gift within the window? For lead-to-donor
  conversion. A lead is an individual with a created date and no gift on or before it; people whose first gift is
  on or before their created date arrived as donors and are left out.
#}

{%- set ages = [1, 3, 6, 12, 24, 36, 60] -%}

with

pocore__entity__person as (select * from {{ ref('pocore__entity__person') }}),

pocore__cohort__person_acquisition as (select * from {{ ref('pocore__cohort__person_acquisition') }}),

-- Leads created before the gift history starts may have given before it: has_gift_history = false.
gift_history as (

    select min(first_gift_date) as history_start
    from pocore__cohort__person_acquisition

),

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

ages as (

    {%- for age in ages %}
    select cast({{ age }} as {{ dbt.type_int() }}) as age_months
    {%- if not loop.last %}
    union all
    {%- endif %}
    {%- endfor %}

),

-- Window is [created_date, window_end).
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
    -- observed = the window's last day (window_end - 1) is on or before as_of
    lead_ages.window_end
        <= cast({{ dbt.dateadd('day', 1, pocore_client_config__as_of_date()) }} as date)       as is_observed,
    lead_ages.has_gift_history
from lead_ages
