{{ config(enabled=pocore_client_config__module_enabled('insights')) }}

{#
  pocore_export__insights_cube — the data behind "Try a different group" in Supporter Insights'
  Test planning tab.
  ONE ROW PER PERIOD x COMBINATION OF DIMENSION VALUES (the client's insights.dimensions).
  Counts and sums only: no person ids, no names. The report re-sums these rows in the browser
  for whatever values someone ticks.

    period        now          the latest month-end: who is in the population today
                  recent       the last 3 month-ends whose outcome window has finished
                  same_season  month-ends 11-13 months before the latest (window finished)
    people        person-months in the cell (for 'now': people)
    gave          of them, how many gave within insights.window_days
    revenue_givers / revenue_nongivers   capped window revenue of those who did / didn't

  Population: individuals, not deceased (the same as groups). Built from foundation:
  pocore_foundation__person__month_end (the month-end snapshots with their gave_<N>d / revenue_<N>d
  outcomes), pocore_foundation__person (who the person is) and the client's own people model (their
  columns, current values: pocore_client_config__client_columns).

  A person appears once per month-end in a period, so 'recent' and 'same_season' count each person
  up to 3 times (person-months).
#}

{%- set insights_settings = pocore_client_config__insights_settings() -%}
{%- set window_days = insights_settings.window_days | int -%}   {#- picks the gave_<N>d / revenue_<N>d / is_complete_<N>d columns -#}
{%- set str = dbt.type_string() -%}
{%- set flt = dbt.type_float() -%}
{%- set client_columns = pocore_client_config__client_columns('people',
        ['person_id', 'months_back'] + pocore_columns__person() + pocore_columns__person_month_end()) -%}

with

pocore_foundation__person__month_end as (select * from {{ ref('pocore_foundation__person__month_end') }}),

pocore_foundation__person as (select * from {{ ref('pocore_foundation__person') }}),
client_people as (
    select
        cast(person_id as {{ dbt.type_string() }}) as person_id
        {%- for c in client_columns %},
        {{ c }}
        {%- endfor %}
    from {{ pocore_client_config__input_model('people') }}
),

-- The latest month-end in the snapshot history ('now').
latest as (

    select max(month_end_date) as latest_month_end
    from pocore_foundation__person__month_end

),

-- Every person x month-end in the population: the month-end snapshot plus who the person is (a
-- dimension can be a column of either), and how many months before the latest month-end it is.
base as (

    select
        pocore_foundation__person__month_end.*,
        {%- for c in pocore_columns__person() %}
        pocore_foundation__person.{{ c }},
        {%- endfor %}
        {%- for c in client_columns %}
        client_people.{{ c }},
        {%- endfor %}
        {{ dbt.datediff('pocore_foundation__person__month_end.month_end_date', 'latest.latest_month_end', 'month') }} as months_back
    from pocore_foundation__person__month_end
    inner join pocore_foundation__person
        on pocore_foundation__person.person_id = pocore_foundation__person__month_end.person_id
    left join client_people
        on client_people.person_id = pocore_foundation__person.person_id
    cross join latest
    where pocore_foundation__person.person_type = 'individual'
      and not pocore_foundation__person.is_deceased

),

-- Month-ends whose outcome window (window_days after the month-end) has fully passed by as_of.
complete_months as (

    select distinct month_end_date
    from base
    where is_complete_{{ window_days }}d

),

-- The 3 latest of those.
recent_months as (

    select month_end_date
    from (
        select month_end_date, row_number() over (order by month_end_date desc) as recency_rank
        from complete_months
    ) as ranked
    where recency_rank <= 3

),

-- Each row once per period it belongs to (a row can be in more than one period).
--   now          months_back = 0: who is in the population today
--   recent       the 3 latest complete month-ends
--   same_season  11-13 months back, complete only: the same time of year as 'now', a year earlier
tagged as (

    select 'now' as period, base.* from base where base.months_back = 0
    union all
    select 'recent' as period, base.* from base
    where base.month_end_date in (select month_end_date from recent_months)
    union all
    select 'same_season' as period, base.* from base
    where base.months_back between 11 and 13 and base.is_complete_{{ window_days }}d

),

-- Each dimension's value per row, computed once so the grouping uses plain columns. A dimension
-- with known values (lifecycle stages, band columns) maps each row to its value's label via the
-- value's SQL rule; any other dimension is its own value as text. Missing values become 'unknown'.
rows_with_dimension_values as (

    select
        period,
        {%- for d in insights_settings.dimensions %}
        {%- if d.bands %}
        case
            {%- for b in d.bands %}
            when {{ b.sql }} then {{ pocore_helpers__string_literal(b.label) }}
            {%- endfor %}
            else 'unknown'
        end                                                         as {{ d.name }},
        {%- else %}
        coalesce(cast({{ d.name }} as {{ str }}), 'unknown')        as {{ d.name }},
        {%- endif %}
        {%- endfor %}
        gave_{{ window_days }}d                                     as gave,
        revenue_{{ window_days }}d                                  as revenue
    from tagged

)

select
    period,
    {%- for d in insights_settings.dimensions %}
    {{ d.name }},
    {%- endfor %}
    count(*)                                                        as people,
    sum(gave)                                                       as gave,
    cast(sum(case when gave = 1 then revenue else 0 end) as {{ flt }}) as revenue_givers,
    cast(sum(case when gave = 0 then revenue else 0 end) as {{ flt }}) as revenue_nongivers
from rows_with_dimension_values
group by period{% for d in insights_settings.dimensions %}, {{ d.name }}{% endfor %}
