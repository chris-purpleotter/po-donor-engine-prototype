{#
  One row per event of any type (gift, experiment_assignment, one type per touch channel), with sequence
  labels computed once for every type. Detail stays in each type's own table, joined on source_id.
  next_gift_date, days_to_next_gift and days_observed look ahead of the event: outcomes, not features.
#}

{%- set has_assignments = var('experiment_assignments_model', none) is not none %}
{%- set has_touches = var('touches_model', none) is not none %}

with

-- Gifts come from the input, not pocore_base__gift: that model reads its sequence labels from here.
pocore_input__gifts as (
    select * from {{ ref('pocore_input__gifts') }}
    where gift_date <= {{ pocore_client_config__as_of_date() }}
),

gift_activities as (

    select
        {{ dbt.concat(["'gift:'", "gift_id"]) }}                      as activity_id,
        person_id,
        gift_date                                                    as activity_date,
        cast('gift' as {{ dbt.type_string() }})                      as activity_type,
        gift_id                                                      as source_id,
        amount,
        (is_kpi_eligible and not is_refund)                          as is_counted
    from pocore_input__gifts

),

{%- if has_assignments %}

pocore_input__experiment_assignment as (select * from {{ ref('pocore_input__experiment_assignment') }}),

pocore_base__person as (select * from {{ ref('pocore_base__person') }}),

experiment_assignment_activities as (

    select
        {{ dbt.concat(["'experiment_assignment:'", "pocore_input__experiment_assignment.experiment_id", "'|'", "pocore_input__experiment_assignment.person_id"]) }} as activity_id,
        pocore_input__experiment_assignment.person_id,
        pocore_input__experiment_assignment.assigned_date            as activity_date,
        cast('experiment_assignment' as {{ dbt.type_string() }})     as activity_type,
        {{ dbt.concat(["pocore_input__experiment_assignment.experiment_id", "'|'", "pocore_input__experiment_assignment.person_id"]) }} as source_id,
        cast(null as {{ pocore_helpers__type_money() }})             as amount,
        true                                                         as is_counted
    from pocore_input__experiment_assignment
    inner join pocore_base__person
        on pocore_base__person.person_id = pocore_input__experiment_assignment.person_id
    where pocore_input__experiment_assignment.assigned_date <= {{ pocore_client_config__as_of_date() }}

),

{%- endif %}

{%- if has_touches %}

pocore_base__touch as (select * from {{ ref('pocore_base__touch') }}),

-- activity_type = the channel, so each channel is numbered separately.
touch_activities as (

    select
        {{ dbt.concat(["touch_channel", "':'", "touch_id"]) }}       as activity_id,
        person_id,
        touch_date                                                   as activity_date,
        touch_channel                                                as activity_type,
        touch_id                                                     as source_id,
        cast(null as {{ pocore_helpers__type_money() }})             as amount,
        true                                                         as is_counted
    from pocore_base__touch

),

{%- endif %}

activities as (

    select * from gift_activities
    {%- if has_assignments %}
    union all
    select * from experiment_assignment_activities
    {%- endif %}
    {%- if has_touches %}
    union all
    select * from touch_activities
    {%- endif %}

),

-- Day number, so the range frames below can mean "an earlier day" / "a later day".
activity_days as (

    select
        activities.*,
        {{ dbt.datediff("cast('1970-01-01' as date)", "activity_date", "day") }} as activity_day,
        case when activity_type = 'gift' and is_counted then activity_date end    as counted_gift_date
    from activities

),

counted_sequence as (

    select
        activity_id,
        row_number() over (
            partition by person_id, activity_type order by activity_date, activity_id
        ) as activity_number,
        lag(activity_date) over (
            partition by person_id, activity_type order by activity_date, activity_id
        ) as previous_same_type_date
    from activities
    where is_counted

),

gift_neighbours as (

    select
        activity_id,
        -- strictly earlier / later days: same-day gifts are left out, their order is unknown
        max(counted_gift_date) over (
            partition by person_id order by activity_day
            range between unbounded preceding and 1 preceding
        ) as last_gift_date,
        min(counted_gift_date) over (
            partition by person_id order by activity_day
            range between 1 following and unbounded following
        ) as next_gift_date
    from activity_days

)

select
    activities.activity_id,
    activities.person_id,
    activities.activity_date,
    activities.activity_type,
    activities.source_id,
    activities.amount,
    activities.is_counted,
    -- last month-end before the event's month: the person's state before the event (a gift on 31 March -> end of February)
    cast({{ dbt.dateadd('day', -1, dbt.date_trunc('month', 'activities.activity_date')) }} as date) as previous_month_end_date,

    counted_sequence.activity_number,
    counted_sequence.previous_same_type_date,
    {{ dbt.datediff("counted_sequence.previous_same_type_date", "activities.activity_date", "day") }} as days_since_previous_same_type,
    gift_neighbours.last_gift_date,
    {{ dbt.datediff("gift_neighbours.last_gift_date", "activities.activity_date", "day") }}           as days_since_last_gift,

    gift_neighbours.next_gift_date,
    {{ dbt.datediff("activities.activity_date", "gift_neighbours.next_gift_date", "day") }}           as days_to_next_gift,
    {{ dbt.datediff("activities.activity_date", pocore_client_config__as_of_date(), "day") }}         as days_observed
from activities
left join counted_sequence on counted_sequence.activity_id = activities.activity_id
inner join gift_neighbours on gift_neighbours.activity_id = activities.activity_id
