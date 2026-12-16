{#
  pocore__event__gift — ONE ROW PER GIFT: every gift and refund in the `gifts` contract dated on or before as_of,
  eligible or not, so totals tie exactly to the input (nothing else is filtered; the sign-off totals
  per category and eligibility, including gifts after as_of, are in pocore_admin__reconciliation).

  The contract columns and what only the engine knows
  (pocore_base__gift, the only gift source): whether the gift counts as "gave", its number in the person's
  giving history, reactivation, and the person's stage when they gave.

  A TRANSACTION FACT of the engine's star: events roll up to any period (revenue by month,
  first gifts by quarter, win-backs by fiscal year) and every amount adds up freely. Person
  attributes are NOT copied here: join pocore__entity__person on person_id to group by them.
  source_system / source_record_id trace the gift back to its source record.

    stage_at_gift   the person's lifecycle stage at the last month-end BEFORE the gift's month,
                    i.e. before the gift could change it (a gift on 31 March reads the stage at
                    28/29 February, not 31 March). Never null: 'not_yet_on_file' when the person had no
                    row at that month-end (they joined the file after it: a first-time giver), 'before_history'
                    when that month-end is before the snapshot history starts (pocore_sql__stage_before).

  Then the client's own columns: every non-contract column of their gifts model, copied with its own name
  (0.21.0), so their foundation__event__gift carries it. A client column with an engine column's name stops the build.
#}

{%- set engine_columns = (adapter.get_columns_in_relation(ref('pocore_base__gift')) | map(attribute='name') | list) + ['stage_at_gift', 'fiscal_year', 'previous_month_end_date'] if execute else [] -%}
{%- set previous_month_end_sql = "cast(" ~ dbt.dateadd('day', -1, dbt.date_trunc('month', 'pocore_base__gift.gift_date')) ~ " as date)" -%}
{%- set client_columns = pocore_client_config__client_columns('gifts', engine_columns) if execute else [] %}

with

pocore_rollup__person__month_end_lookback as (select * from {{ ref('pocore_rollup__person__month_end_lookback') }}),

pocore_base__gift as (select * from {{ ref('pocore_base__gift') }}),

-- the first month-end of the snapshot history: earlier month-ends are 'before_history', not 'not_yet_on_file'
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

    -- engine definitions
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

    -- keys to the shape tables, so their columns filter gift metrics (DESIGN_pre_1_0.md §3 rule 6):
    -- (person_id, fiscal_year) -> pocore__snapshot__person_fiscal_year (individuals); (person_id, previous_month_end_date)
    -- -> pocore__snapshot__person_month_end, the month-end before the gift (where stage_at_gift comes from)
    {{ pocore_helpers__fiscal_year('pocore_base__gift.gift_date') }}            as fiscal_year,
    {{ previous_month_end_sql }}                                                  as previous_month_end_date
    {%- for column in client_columns %},
    client_gifts.{{ column }}
    {%- endfor %}
from pocore_base__gift
-- the stage at the month-end before the gift's month (the first of the gift's month, minus one day)
left join pocore_rollup__person__month_end_lookback
    on  pocore_rollup__person__month_end_lookback.person_id     = pocore_base__gift.person_id
    and pocore_rollup__person__month_end_lookback.month_end_date = {{ previous_month_end_sql }}
left join client_gifts
    on cast(client_gifts.gift_id as {{ dbt.type_string() }}) = pocore_base__gift.gift_id
cross join history_start
