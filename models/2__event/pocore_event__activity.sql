{#
  pocore_event__activity — ONE ROW PER EVENT, every type: the event spine (DESIGN_pre_1_0.md §2).
  EVENT layer: one row per thing that happened to a person, with shared columns only. Each type keeps its own
  typed detail table (gifts: pocore_event__gift), keyed by source_id; join it when a question needs the detail.

  Types today: gift (every gift and refund in the contract dated on or before as_of; read from pocore_input__gifts,
  because pocore_event__gift takes its sequence labels from here), experiment_assignment (when
  experiment_assignments_model is set; only people in pocore_entity__person), and one type per touch channel
  (email, mail, call, sms, event, petition) when touches_model is set (detail: pocore_event__touch). A new type
  is a new CTE here plus its own input and detail table; the labels below need no change.

    activity_id     '<activity_type>:<source_id>', the same on every rebuild
    source_id       the key of the row in the type's detail table (gift_id; experiment_id|person_id; touch_id)
    amount          money on the event, null when the type has none
    is_counted      the type's "real event" rule. gift: eligible and not a refund. experiment_assignment and
                    touches: always (conform sends only touches that happened).
                    The sequence labels count only these rows.

  Link to the month-end table:
    previous_month_end_date         the last month-end BEFORE the event's month (a gift on 31 March reads 28/29
                                    February), as pocore__gift.stage_at_gift does: the person's state before the
                                    event could change it. Joins pocore__person__month_end on person_id and
                                    month_end_date; no row there when it is outside the snapshot history.

  Sequence labels, all as of the event (nothing after it):
    activity_number                 1, 2, 3 ... among the person's counted events of the same type, by date then
                                    activity_id. Null when not counted. For gifts this equals gift_number.
    previous_same_type_date         the date of the person's previous counted event of the same type (same-day
                                    events count, in activity_id order). For gifts this equals previous_gift_date.
    days_since_previous_same_type   days from previous_same_type_date to this event
    last_gift_date                  the person's latest counted gift on an EARLIER day (same-day gifts excluded,
                                    their order against other events that day is unknown)
    days_since_last_gift            days from last_gift_date to this event

  Outcome columns (look-ahead: they use data after the event, so never use them as features for a model that
  predicts them):
    next_gift_date      the person's first counted gift on a LATER day, up to as_of
    days_to_next_gift   days from this event to next_gift_date; null when none yet
    days_observed       days from this event to as_of: how long a next gift could have been seen (censoring)
#}

{%- set has_assignments = var('experiment_assignments_model', none) is not none %}
{%- set has_touches = var('touches_model', none) is not none %}

with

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

pocore_entity__person as (select * from {{ ref('pocore_entity__person') }}),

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
    inner join pocore_entity__person
        on pocore_entity__person.person_id = pocore_input__experiment_assignment.person_id
    where pocore_input__experiment_assignment.assigned_date <= {{ pocore_client_config__as_of_date() }}

),

{%- endif %}

{%- if has_touches %}

pocore_event__touch as (select * from {{ ref('pocore_event__touch') }}),

-- activity_type = the channel, so the labels number each person's emails, mailings ... separately.
touch_activities as (

    select
        {{ dbt.concat(["touch_channel", "':'", "touch_id"]) }}       as activity_id,
        person_id,
        touch_date                                                   as activity_date,
        touch_channel                                                as activity_type,
        touch_id                                                     as source_id,
        cast(null as {{ pocore_helpers__type_money() }})             as amount,
        true                                                         as is_counted
    from pocore_event__touch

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

-- A whole-number day for each event, so the window frames below can say "an earlier day" and "a later day".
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
