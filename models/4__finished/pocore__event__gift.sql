{#
  Every gift and refund dated on or before as_of, eligible or not, so totals tie to the input.
  The client's non-contract gift columns are appended under their own names; a name clash with an engine column stops the build.
#}

{%- set engine_columns = (adapter.get_columns_in_relation(ref('pocore_base__gift')) | map(attribute='name') | list) + ['stage_at_gift', 'fiscal_year', 'previous_month_end_date'] if execute else [] -%}
{%- set previous_month_end_sql = "cast(" ~ dbt.dateadd('day', -1, dbt.date_trunc('month', 'pocore_base__gift.gift_date')) ~ " as date)" -%}
{%- set client_columns = pocore_client_config__client_columns('gifts', engine_columns) if execute else [] %}

with

pocore_rollup__person__month_end_lookback as (select * from {{ ref('pocore_rollup__person__month_end_lookback') }}),

pocore_base__gift as (select * from {{ ref('pocore_base__gift') }}),

-- month-ends before this are 'before_history', not 'not_yet_on_file'
history_start as (
    select min(month_end_date) as first_month_end_date from pocore_rollup__person__month_end_lookback
),

client_gifts as (select * from {{ pocore_client_config__input_model('gifts') }})

select
    pocore_base__gift.gift_id,
    pocore_base__gift.person_id,
    pocore_base__gift.gift_date,
    pocore_base__gift.amount,
    pocore_base__gift.gift_type,
    pocore_base__gift.recurring_schedule_id,
    pocore_base__gift.is_refund,
    pocore_base__gift.gift_category,
    pocore_base__gift.is_kpi_eligible,
    pocore_base__gift.exclusion_reason,
    pocore_base__gift.source_system,
    pocore_base__gift.source_record_id,

    pocore_base__gift.is_qualifying,
    pocore_base__gift.is_recurring_payment,
    pocore_base__gift.is_first_recurring_payment,
    pocore_base__gift.gift_number,
    pocore_base__gift.is_first_gift,
    pocore_base__gift.is_reactivation_gift,
    pocore_base__gift.previous_gift_date,
    pocore_base__gift.days_since_previous_gift,
    {{ pocore_sql__stage_before(
        'pocore_rollup__person__month_end_lookback.lifecycle_stage',
        previous_month_end_sql,
        'history_start.first_month_end_date'
    ) }}                                                                          as stage_at_gift,

    {{ pocore_helpers__fiscal_year('pocore_base__gift.gift_date') }}            as fiscal_year,
    {{ previous_month_end_sql }}                                                  as previous_month_end_date
    {%- for column in client_columns %},
    client_gifts.{{ column }}
    {%- endfor %}
from pocore_base__gift
-- the month-end BEFORE the gift's month, so the stage is not yet changed by the gift
left join pocore_rollup__person__month_end_lookback
    on  pocore_rollup__person__month_end_lookback.person_id     = pocore_base__gift.person_id
    and pocore_rollup__person__month_end_lookback.month_end_date = {{ previous_month_end_sql }}
left join client_gifts
    on cast(client_gifts.gift_id as {{ dbt.type_string() }}) = pocore_base__gift.gift_id
cross join history_start
