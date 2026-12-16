{{ config(materialized='table') }}
{#
  client_people: this test client's own facts about each person worked out from the engine's tables, one row per
  person (the pattern for a custom cohort label). first_gift_campaign: the campaign code of the person's first gift
  (campaign_code is this client's own gift column, copied onto foundation__event__gift). Every metric that reaches the
  person entity can group by it: person__first_gift_campaign (new-donor value by age, sustainer retention ...).
#}

with

people as (select * from {{ ref('foundation__entity__person') }}),

first_gifts as (

    select person_id, campaign_code
    from {{ ref('foundation__event__gift') }}
    where is_first_gift

)

select
    people.person_id,
    coalesce(first_gifts.campaign_code, 'none')     as first_gift_campaign
from people
left join first_gifts
    on first_gifts.person_id = people.person_id
