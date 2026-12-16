{#
  Sign-off numbers from the input as delivered. Every gift is counted once, including gifts after as_of
  (is_after_as_of). gifts and net_amount add up across any grouping; distinct donors would not, so they're not here.
#}

with

pocore_input__gifts as (select * from {{ ref('pocore_input__gifts') }}),

pocore_input__people as (select * from {{ ref('pocore_input__people') }}),

-- 'unknown' only if the relationships test on gifts.person_id was skipped or failed
gifts as (

    select
        pocore_input__gifts.*,
        coalesce(pocore_input__people.person_type, 'unknown')   as person_type
    from pocore_input__gifts
    left join pocore_input__people
        on pocore_input__people.person_id = pocore_input__gifts.person_id

)

select
    {{ pocore_helpers__fiscal_year('gift_date') }}                          as giving_year,
    cast({{ dbt.date_trunc('month', 'gift_date') }} as date)     as gift_month,
    gift_category,
    person_type,
    is_kpi_eligible,
    exclusion_reason,
    gift_type,
    is_refund,
    (gift_date > {{ pocore_client_config__as_of_date() }})                                as is_after_as_of,
    count(*)                                                     as gifts,
    sum(amount)                                                  as net_amount
from gifts
group by
    {{ pocore_helpers__fiscal_year('gift_date') }},
    cast({{ dbt.date_trunc('month', 'gift_date') }} as date),
    gift_category, person_type, is_kpi_eligible, exclusion_reason, gift_type, is_refund,
    (gift_date > {{ pocore_client_config__as_of_date() }})
