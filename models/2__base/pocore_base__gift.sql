{#
  One row per gift, refunds and ineligible gifts included, with the engine's gift-level flags.
  "Real gift" = KPI-eligible and not a refund. Everything downstream except admin reads gifts from here.
#}
with
    pocore_input__gifts as (
        select * from {{ ref("pocore_input__gifts") }}
        where gift_date <= {{ pocore_client_config__as_of_date() }}
    ),

    eligible_gift_sequence as (

        select
            source_id                   as gift_id,
            activity_number             as gift_number,
            previous_same_type_date     as previous_gift_date
        from {{ ref('pocore_base__activity') }}
        where activity_type = 'gift' and is_counted

    ),

    -- first real payment of each recurring schedule = the sign-up; same-day ties go to the lowest gift_id (no times)
    schedule_starts as (

        select recurring_schedule_id, gift_date as first_payment_date, gift_id as first_payment_gift_id
        from (
            select
                recurring_schedule_id,
                gift_date,
                gift_id,
                row_number() over (partition by recurring_schedule_id order by gift_date, gift_id) as payment_order
            from pocore_input__gifts
            where is_kpi_eligible and gift_type = 'recurring' and not is_refund
        ) as schedule_payments
        where payment_order = 1

    )

select
    pocore_input__gifts.gift_id,
    pocore_input__gifts.person_id,
    pocore_input__gifts.gift_date,

    pocore_input__gifts.amount,
    pocore_input__gifts.gift_type,
    pocore_input__gifts.is_refund,
    pocore_input__gifts.is_kpi_eligible,
    pocore_input__gifts.gift_category,
    pocore_input__gifts.recurring_schedule_id,
    pocore_input__gifts.exclusion_reason,
    pocore_input__gifts.source_system,
    pocore_input__gifts.source_record_id,

    -- coalesce: first_payment_gift_id is null when there is no schedule, which would make the flag null
    coalesce(
        pocore_input__gifts.is_kpi_eligible
        and not pocore_input__gifts.is_refund
        and (
            pocore_input__gifts.gift_type = 'one_time'
            or pocore_input__gifts.gift_id = schedule_starts.first_payment_gift_id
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
        and pocore_input__gifts.gift_id = schedule_starts.first_payment_gift_id,
        false
    ) as is_first_recurring_payment,

    -- null / false for refunds and ineligible gifts (no eligible_gift_sequence row)
    eligible_gift_sequence.gift_number,
    coalesce(eligible_gift_sequence.gift_number = 1, false) as is_first_gift,
    eligible_gift_sequence.previous_gift_date,
    {{ dbt.datediff("eligible_gift_sequence.previous_gift_date", "pocore_input__gifts.gift_date", "day") }} as days_since_previous_gift,
    -- win-back: more than active_days since the previous real gift; first gifts are false
    coalesce(
        {{ dbt.datediff("eligible_gift_sequence.previous_gift_date", "pocore_input__gifts.gift_date", "day") }}
            > {{ pocore_engine_config__active_days() }},
        false
    ) as is_reactivation_gift
from pocore_input__gifts
left join
    eligible_gift_sequence
    on eligible_gift_sequence.gift_id = pocore_input__gifts.gift_id
left join
    schedule_starts
    on schedule_starts.recurring_schedule_id = pocore_input__gifts.recurring_schedule_id
