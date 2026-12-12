{#
  pocore_foundation__spend — ONE ROW PER MONTH x CHANNEL x VENDOR (v0.13.0, optional): acquisition
  spend as the client reported it, summed. vendor = 'unspecified' where the client gave none.
  Always built: without spend_model it has no rows (dbt v2 can't build a project whose metrics sit on a
  switched-off semantic model). A fact, not an answer: cost per new donor is worked out in the cohort module
  (pocore_foundation__person__acquisition), by fiscal year, so a sign-up in March paid for in
  February still lines up.
#}

{#- vendor is optional in the contract: null becomes 'unspecified' so it can be a key. -#}
{%- if var('spend_model', none) is none %}

select
    cast(null as date)                                   as month,
    cast(null as {{ dbt.type_int() }})                   as fiscal_year,
    cast(null as {{ dbt.type_string() }})                as channel,
    cast(null as {{ dbt.type_string() }})                as vendor,
    cast(null as {{ pocore_helpers__type_money() }})     as amount
from (select 1 as placeholder) as no_spend
where 1 = 0

{%- else %}

with

pocore_input__spend as (select * from {{ ref('pocore_input__spend') }})

select
    month,
    {{ pocore_helpers__fiscal_year('month') }}           as fiscal_year,
    channel,
    coalesce(vendor, 'unspecified')                      as vendor,
    sum(amount)                                          as amount
from pocore_input__spend
where month <= {{ pocore_client_config__as_of_date() }}
group by month, channel, coalesce(vendor, 'unspecified')

{%- endif %}
