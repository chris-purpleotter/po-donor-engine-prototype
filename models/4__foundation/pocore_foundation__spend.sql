{{ config(enabled=var('spend_model', none) is not none) }}
{#
  pocore_foundation__spend — ONE ROW PER MONTH x CHANNEL x VENDOR (v0.13.0, optional): acquisition
  spend as the client reported it, summed. vendor = 'unspecified' where the client gave none.
  A fact, not an answer: cost per new donor is worked out in the cohort module
  (pocore_cohort__person__acquisition_cost), by fiscal year, so a sign-up in March paid for in
  February still lines up.
#}

{#- vendor is optional in the contract: null becomes 'unspecified' so it can be a key. -#}
with

pocore_input__spend as (select * from {{ ref('pocore_input__spend') }})

select
    month,
    {{ pocore_helpers__fiscal_year('month') }}           as fiscal_year,
    channel,
    coalesce(vendor, 'unspecified')                      as vendor,
    sum(amount)                                          as amount,
    month > {{ pocore_client_config__as_of_date() }}     as is_after_as_of
from pocore_input__spend
group by month, channel, coalesce(vendor, 'unspecified')
