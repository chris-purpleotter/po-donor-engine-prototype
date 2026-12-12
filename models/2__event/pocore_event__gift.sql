{%- if var('gifts_extra_columns', none) -%}
    {{ exceptions.raise_compiler_error("po_core: var 'gifts_extra_columns' was removed in step 4 (client columns): custom rollups' `where` can name any column of your conform gifts model directly (no attr_ prefix). Delete the setting.") }}
{%- endif -%}
{#
  pocore_event__gift — ONE ROW PER GIFT: every gift in the contract, refunds and ineligible
  gifts included. EVENT layer: one row per thing that happened, labelled; no aggregation.

  The gift's contract columns (from pocore_input__gifts) and the engine's gift-level definitions. The
  client's own gift columns stay on their gifts model (custom rollups join them; pocore_client_config__client_columns). The single source for both:
  rollups and the foundation read gifts ONLY from here, never from pocore_input__gifts, so the
  definitions can't drift. Column definitions: _pocore_event.yml.

  DATA THROUGH: only gifts dated on or before as_of (the date the data is complete through) enter the
  engine. Later rows stay in pocore_input__gifts, where the admin reconciliation counts them.

  "Real gift" below means KPI-eligible and not a refund. The definitions:
    is_qualifying               counts as "gave": a real gift that is one-time, or the first
                                payment of a recurring schedule (a new sign-up)
    is_recurring_payment        a real recurring payment (any payment in a schedule)
    is_first_recurring_payment  a real recurring payment on its schedule's first payment date
    gift_number / is_first_gift / previous_gift_date / days_since_previous_gift
                                the person's real gifts in order (date, then gift_id);
                                null / false for refunds and ineligible gifts
    is_reactivation_gift        a real gift more than pocore_engine_config__active_days() (365)
                                days after the person's previous real gift
#}
with
    pocore_input__gifts as (
        select * from {{ ref("pocore_input__gifts") }}
        where gift_date <= {{ pocore_client_config__as_of_date() }}
    ),


    -- Each person's real gifts in order, with the gap since the one before.
    -- gift_id breaks ties between gifts on the same day, so the order is stable.
    eligible_gift_sequence as (

        select
            gift_id,
            row_number() over (
                partition by person_id order by gift_date, gift_id
            ) as gift_number,
            lag(gift_date) over (
                partition by person_id order by gift_date, gift_id
            ) as previous_gift_date,
            gift_date
        from pocore_input__gifts
        where is_kpi_eligible and not is_refund

    ),

    eligible_gift_gaps as (

        select
            gift_id,
            gift_number,
            previous_gift_date,
            {{ dbt.datediff("previous_gift_date", "gift_date", "day") }} as days_since_previous_gift  -- null for the first gift
        from eligible_gift_sequence

    ),

    -- First real payment of each recurring schedule = the sign-up date.
    schedule_starts as (

        select recurring_schedule_id, min(gift_date) as first_payment_date
        from pocore_input__gifts
        where is_kpi_eligible and gift_type = 'recurring' and not is_refund
        group by recurring_schedule_id

    )

select
    pocore_input__gifts.gift_id,
    pocore_input__gifts.person_id,
    pocore_input__gifts.gift_date,

    -- the gift as the contract has it (so person-level models need nothing else)
    pocore_input__gifts.amount,
    pocore_input__gifts.gift_type,
    pocore_input__gifts.is_refund,
    pocore_input__gifts.is_kpi_eligible,
    pocore_input__gifts.gift_category,
    pocore_input__gifts.recurring_schedule_id,
    pocore_input__gifts.exclusion_reason,
    pocore_input__gifts.source_system,
    pocore_input__gifts.source_record_id,

    -- the engine's definitions.
    -- coalesce(..., false): schedule_starts.first_payment_date is null for one-time gifts and
    -- gifts with no schedule id (left join), which would otherwise make the flag null.
    coalesce(
        pocore_input__gifts.is_kpi_eligible
        and not pocore_input__gifts.is_refund
        and (
            pocore_input__gifts.gift_type = 'one_time'
            or pocore_input__gifts.gift_date = schedule_starts.first_payment_date
        ),
        false
    ) as is_qualifying,
    (
        pocore_input__gifts.is_kpi_eligible
        and not pocore_input__gifts.is_refund
        and pocore_input__gifts.gift_type = 'recurring'
    ) as is_recurring_payment,
    coalesce(
        pocore_input__gifts.is_kpi_eligible
        and not pocore_input__gifts.is_refund
        and pocore_input__gifts.gift_type = 'recurring'
        and pocore_input__gifts.gift_date = schedule_starts.first_payment_date,
        false
    ) as is_first_recurring_payment,

    -- the person's real gifts in order (null / false for refunds and ineligible gifts: no
    -- eligible_gift_gaps row)
    eligible_gift_gaps.gift_number,
    coalesce(eligible_gift_gaps.gift_number = 1, false) as is_first_gift,
    eligible_gift_gaps.previous_gift_date,
    eligible_gift_gaps.days_since_previous_gift,
    -- a win-back: more than active_days (365) since the person's previous real gift; first gifts never count
    coalesce(
        eligible_gift_gaps.previous_gift_date is not null
        and eligible_gift_gaps.days_since_previous_gift > {{ pocore_engine_config__active_days() }},
        false
    ) as is_reactivation_gift
from pocore_input__gifts
left join
    eligible_gift_gaps
    on eligible_gift_gaps.gift_id = pocore_input__gifts.gift_id
left join
    schedule_starts
    on schedule_starts.recurring_schedule_id = pocore_input__gifts.recurring_schedule_id
