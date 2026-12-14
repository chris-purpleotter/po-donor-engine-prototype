-- Terms (pocore__person__segment__term) agree with month-to-month membership changes, never overlap,
-- and next_gave_date agrees with gave_<N>d. Any row returned is a failure.

with

pocore__person__segment__term as (select * from {{ ref('pocore__person__segment__term') }}),

membership as (
    select person_id, segment_id, month_end_date,
           cast({{ dbt.dateadd('day', -1, dbt.date_trunc('month', 'month_end_date')) }} as date) as previous_month_end
    from {{ ref('pocore__person__segment__month_end') }}
),

pocore__person__month_end as (select * from {{ ref('pocore__person__month_end') }}),

month_ends as (
    select distinct month_end_date,
           cast({{ dbt.dateadd('day', -1, dbt.date_trunc('month', 'month_end_date')) }} as date) as previous_month_end
    from pocore__person__month_end
),

first_month_end as (select min(month_end_date) as month_end_date from month_ends),

-- members now who weren't members at the previous month-end (none at the first month-end: no history)
entering as (
    select membership.segment_id, membership.month_end_date, count(*) as people
    from membership
    left join membership as before
        on before.person_id = membership.person_id and before.segment_id = membership.segment_id
       and before.month_end_date = membership.previous_month_end
    where before.person_id is null
      and membership.month_end_date > (select month_end_date from first_month_end)
    group by membership.segment_id, membership.month_end_date
),

-- members at the previous month-end who aren't members now
leaving as (
    select before.segment_id, month_ends.month_end_date, count(*) as people
    from membership as before
    inner join month_ends on month_ends.previous_month_end = before.month_end_date
    left join membership
        on membership.person_id = before.person_id and membership.segment_id = before.segment_id
       and membership.month_end_date = month_ends.month_end_date
    where membership.person_id is null
    group by before.segment_id, month_ends.month_end_date
),

joins as (
    select segment_id, joined_month_end as month_end_date, count(*) as people
    from pocore__person__segment__term
    where not is_joined_before_data
    group by segment_id, joined_month_end
),

leaves as (
    select segment_id, left_month_end as month_end_date, count(*) as people
    from pocore__person__segment__term
    where left_month_end is not null
    group by segment_id, left_month_end
),

flows_mismatch as (
    select coalesce(entering.segment_id, joins.segment_id) as segment_id,
           cast(coalesce(entering.month_end_date, joins.month_end_date) as {{ dbt.type_string() }}) as detail,
           'terms joining differ from people entering' as problem
    from entering
    full outer join joins on joins.segment_id = entering.segment_id and joins.month_end_date = entering.month_end_date
    where coalesce(entering.people, 0) <> coalesce(joins.people, 0)
    union all
    select coalesce(leaving.segment_id, leaves.segment_id),
           cast(coalesce(leaving.month_end_date, leaves.month_end_date) as {{ dbt.type_string() }}),
           'terms leaving differ from people leaving'
    from leaving
    full outer join leaves on leaves.segment_id = leaving.segment_id and leaves.month_end_date = leaving.month_end_date
    where coalesce(leaving.people, 0) <> coalesce(leaves.people, 0)
),

next_term as (
    select
        person_id, segment_id, term_number, left_month_end,
        lead(joined_month_end) over (partition by person_id, segment_id order by term_number) as next_joined_month_end
    from pocore__person__segment__term
),

overlapping_terms as (
    select segment_id, cast(person_id as {{ dbt.type_string() }}) as detail,
           'a term starts before the previous one ended' as problem
    from next_term
    where next_joined_month_end is not null
      and (left_month_end is null or next_joined_month_end < left_month_end)
),

next_gave as (
    select 'foundation' as segment_id, cast(person_id as {{ dbt.type_string() }}) as detail,
           'gave_<N>d disagrees with next_gave_date' as problem
    from pocore__person__month_end
    where {% for w in po_core.pocore_engine_config__kpi_windows() %}
          gave_{{ w }}d <> case when next_gave_date <= cast({{ dbt.dateadd('day', w, 'month_end_date') }} as date) then 1 else 0 end
          {%- if not loop.last %} or {% endif %}
          {%- endfor %}
)

select * from flows_mismatch
union all select * from overlapping_terms
union all select * from next_gave
