{#
  One row per month x channel x vendor: acquisition spend as reported, summed.
  Always built; with no spend_model it has no rows. Cost per new donor is in pocore__cohort__person_acquisition.
#}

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
    coalesce(vendor, 'unspecified')                      as vendor,  -- optional in the contract; a key here
    sum(amount)                                          as amount
from pocore_input__spend
where month <= {{ pocore_client_config__as_of_date() }}
group by month, channel, coalesce(vendor, 'unspecified')

{%- endif %}
