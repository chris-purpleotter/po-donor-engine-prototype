{#
  pocore_admin__reconciliation — the sign-off numbers (SPEC §6.4).
  ONE ROW PER month x gift_category x person_type x eligibility/exclusion_reason x gift_type x refund
  x is_after_as_of.

  Every gift in the canonical input is here exactly once (nothing is dropped, including gifts
  after as_of, which are flagged). gifts and net_amount ADD UP across any grouping, so any tool
  can total it however it likes:
    "2025: $4.2M = $3.9M eligible + $180K capital_campaign + $120K event_fmv"
    recurring share by month = recurring gifts / all non-refund gifts
  No distinct-donor counts here: they don't add up across rows (see pocore_admin__health).

  Reads the contract (pocore_input__*), not the event layer: this is the input as delivered.
  giving_year is the fiscal year (pocore_helpers__fiscal_year); it is fixed by gift_month, so
  grouping by it doesn't add rows.
#}

with

pocore_input__gifts as (select * from {{ ref('pocore_input__gifts') }}),

pocore_input__people as (select * from {{ ref('pocore_input__people') }}),

-- Every gift, with the giver's person_type ('unknown' if the person_id isn't in people; the
-- relationships test on gifts.person_id normally rules that out).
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
