{#
  pocore__gift — ONE ROW PER GIFT: every gift and refund in the `gifts` contract dated on or before as_of,
  eligible or not, so totals tie exactly to the input (nothing else is filtered; the sign-off totals
  per category and eligibility, including gifts after as_of, are in pocore_admin__reconciliation).

  The contract columns and what only the engine knows
  (pocore_event__gift, the only gift source): whether the gift counts as "gave", its number in the person's
  giving history, reactivation, and the person's stage when they gave.

  A TRANSACTION FACT of the engine's star: events roll up to any period (revenue by month,
  first gifts by quarter, win-backs by fiscal year) and every amount adds up freely. Person
  attributes are NOT copied here: join pocore__person on person_id to group by them.
  source_system / source_record_id trace the gift back to its source record.

    stage_at_gift   the person's lifecycle stage at the last month-end BEFORE the gift's month,
                    i.e. before the gift could change it (a gift on 31 March reads the stage at
                    28/29 February, not 31 March). Null when there is no snapshot for that
                    month-end: gifts before the snapshot history starts, gifts dated after the month
                    that follows the latest snapshot month-end (after as_of), and gifts by people
                    whose record was created after that month-end.

  Then the client's own columns: every non-contract column of their gifts model, copied with its own name
  (0.21.0), so their foundation__gift carries it. A client column with an engine column's name stops the build.
#}

{%- set engine_columns = (adapter.get_columns_in_relation(ref('pocore_event__gift')) | map(attribute='name') | list) + ['stage_at_gift'] if execute else [] -%}
{%- set client_columns = pocore_client_config__client_columns('gifts', engine_columns) if execute else [] %}

with

pocore_rollup__person__month_end_lookback as (select * from {{ ref('pocore_rollup__person__month_end_lookback') }}),

pocore_event__gift as (select * from {{ ref('pocore_event__gift') }}),

client_gifts as (select * from {{ pocore_client_config__input_model('gifts') }}),

-- Each person's lifecycle stage at each month-end.
snapshots as (

    select person_id, snapshot_date, lifecycle_stage
    from pocore_rollup__person__month_end_lookback

),

-- The month-end before each gift's month: the first of the gift's month, minus one day.
gift_months as (

    select
        gift_id,
        cast({{ dbt.dateadd('day', -1, dbt.date_trunc('month', 'gift_date')) }} as date) as previous_month_end
    from pocore_event__gift

)

select
    pocore_event__gift.gift_id,
    pocore_event__gift.person_id,
    pocore_event__gift.gift_date,
    pocore_event__gift.amount,
    pocore_event__gift.gift_type,
    pocore_event__gift.recurring_schedule_id,
    pocore_event__gift.is_refund,
    pocore_event__gift.gift_category,
    pocore_event__gift.is_kpi_eligible,
    pocore_event__gift.exclusion_reason,
    pocore_event__gift.source_system,
    pocore_event__gift.source_record_id,

    -- engine definitions
    pocore_event__gift.is_qualifying,
    pocore_event__gift.is_recurring_payment,
    pocore_event__gift.is_first_recurring_payment,
    pocore_event__gift.gift_number,
    pocore_event__gift.is_first_gift,
    pocore_event__gift.is_reactivation_gift,
    pocore_event__gift.previous_gift_date,
    pocore_event__gift.days_since_previous_gift,
    snapshots.lifecycle_stage                    as stage_at_gift
    {%- for column in client_columns %},
    client_gifts.{{ column }}
    {%- endfor %}
from pocore_event__gift
inner join gift_months
    on gift_months.gift_id = pocore_event__gift.gift_id
left join snapshots
    on  snapshots.person_id     = pocore_event__gift.person_id
    and snapshots.snapshot_date = gift_months.previous_month_end
left join client_gifts
    on cast(client_gifts.gift_id as {{ dbt.type_string() }}) = pocore_event__gift.gift_id
