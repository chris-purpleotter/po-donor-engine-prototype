{{ config(enabled=var('touches_model', none) is not none) }}
{#
  pocore_rollup__person__month_end_touch — ONE ROW PER PERSON x MONTH-END (the lookback's rows): contact pressure
  as of each month-end, for the channels in module__touches.channels. Looking BACK only (features).

  Per listed channel:
    <channel>_count_3m          touches in the 3 calendar months ending at the month-end
    <channel>_count_12m         touches in the 12 calendar months ending at the month-end
    days_since_last_<channel>   days from the person's latest touch on or before the month-end; null when none

  Coverage: a channel's history starts at module__touches.coverage_start.<channel>, or its earliest touch. A count
  is null unless its whole window is on or after that date; days_since_last is null before it. Null means "we
  can't know", never zero.

  Cost: touches are totalled per person x channel x month first, then laid alongside the month-end rows and
  windowed, so a touch is never copied onto every later month-end (DESIGN_touches.md, spike).
#}
{%- set settings = pocore_client_config__module('touches') -%}
{%- set channels = settings.channels -%}
{%- for channel in channels %}
    {%- if channel not in pocore_engine_config__touch_channels() -%}
        {{ exceptions.raise_compiler_error("po_core: module__touches.channels has '" ~ channel ~ "'. Channels: " ~ pocore_engine_config__touch_channels() | join(', ')) }}
    {%- endif -%}
{%- endfor %}
{%- for channel in settings.coverage_start %}
    {%- if channel not in channels -%}
        {{ exceptions.raise_compiler_error("po_core: module__touches.coverage_start has '" ~ channel ~ "', which is not in module__touches.channels.") }}
    {%- endif -%}
{%- endfor %}

with

pocore_rollup__person__month_end_lookback as (select * from {{ ref('pocore_rollup__person__month_end_lookback') }}),

{%- if var('touches_model', none) is not none and channels | length > 0 %}

pocore_event__touch as (select * from {{ ref('pocore_event__touch') }}),

listed_touches as (
    select * from pocore_event__touch
    where touch_channel in ({% for channel in channels %}'{{ channel }}'{{ ", " if not loop.last }}{% endfor %})
),

-- Where each channel's history starts: the setting, else its earliest touch.
coverage as (
    select
        touch_channel,
        {%- if settings.coverage_start | length > 0 %}
        coalesce(
            case touch_channel
                {%- for channel, start in settings.coverage_start.items() %}
                when '{{ channel }}' then cast('{{ start }}' as date)
                {%- endfor %}
            end,
            min(touch_date)
        )                                                                               as coverage_start_date
        {%- else %}
        min(touch_date)                                                                 as coverage_start_date
        {%- endif %}
    from listed_touches
    group by touch_channel
),

-- Touches per person x channel x calendar month.
monthly_touches as (
    select
        person_id,
        touch_channel,
        {{ dbt.datediff("cast('1970-01-01' as date)", "touch_date", "month") }}        as month_index,
        count(*)                                                                        as touches,
        max(touch_date)                                                                 as last_touch_date
    from listed_touches
    group by person_id, touch_channel, {{ dbt.datediff("cast('1970-01-01' as date)", "touch_date", "month") }}
),

-- Every month-end row once per listed channel, with no touches of its own.
month_end_rows as (
    select
        pocore_rollup__person__month_end_lookback.person_id,
        coverage.touch_channel,
        pocore_rollup__person__month_end_lookback.month_end_date,
        {{ dbt.datediff("cast('1970-01-01' as date)", "pocore_rollup__person__month_end_lookback.month_end_date", "month") }} as month_index,
        0                                                                               as touches,
        cast(null as date)                                                              as last_touch_date
    from pocore_rollup__person__month_end_lookback
    cross join coverage
),

stacked as (
    select person_id, touch_channel, cast(null as date) as month_end_date, month_index, touches, last_touch_date
    from monthly_touches
    union all
    select person_id, touch_channel, month_end_date, month_index, touches, last_touch_date
    from month_end_rows
),

windowed as (
    select
        person_id,
        touch_channel,
        month_end_date,
        month_index,
        sum(touches) over (
            partition by person_id, touch_channel order by month_index range between 2 preceding and current row
        )                                                                               as count_3m,
        sum(touches) over (
            partition by person_id, touch_channel order by month_index range between 11 preceding and current row
        )                                                                               as count_12m,
        max(last_touch_date) over (
            partition by person_id, touch_channel order by month_index range between unbounded preceding and current row
        )                                                                               as last_touch_date
    from stacked
),

-- Only the month-end rows, with coverage applied: a window counts only if it starts on or after the channel's
-- coverage start (the window's first day is the first of the month 2 or 11 months back).
per_channel as (
    select
        windowed.person_id,
        windowed.touch_channel,
        windowed.month_end_date,
        case when cast({{ dbt.dateadd('month', -2, dbt.date_trunc('month', 'windowed.month_end_date')) }} as date)
                  >= coverage.coverage_start_date then windowed.count_3m end            as count_3m,
        case when cast({{ dbt.dateadd('month', -11, dbt.date_trunc('month', 'windowed.month_end_date')) }} as date)
                  >= coverage.coverage_start_date then windowed.count_12m end           as count_12m,
        case when windowed.month_end_date >= coverage.coverage_start_date
             then {{ dbt.datediff('windowed.last_touch_date', 'windowed.month_end_date', 'day') }} end as days_since_last
    from windowed
    inner join coverage on coverage.touch_channel = windowed.touch_channel
    where windowed.month_end_date is not null
)

select
    pocore_rollup__person__month_end_lookback.person_id,
    pocore_rollup__person__month_end_lookback.month_end_date
    {%- for channel in channels %},
    max(case when per_channel.touch_channel = '{{ channel }}' then per_channel.count_3m end)        as {{ channel }}_count_3m,
    max(case when per_channel.touch_channel = '{{ channel }}' then per_channel.count_12m end)       as {{ channel }}_count_12m,
    max(case when per_channel.touch_channel = '{{ channel }}' then per_channel.days_since_last end) as days_since_last_{{ channel }}
    {%- endfor %}
from pocore_rollup__person__month_end_lookback
left join per_channel
    on  per_channel.person_id      = pocore_rollup__person__month_end_lookback.person_id
    and per_channel.month_end_date = pocore_rollup__person__month_end_lookback.month_end_date
group by pocore_rollup__person__month_end_lookback.person_id, pocore_rollup__person__month_end_lookback.month_end_date

{%- else %}

-- no listed channels: the keys only
month_end_keys as (select person_id, month_end_date from pocore_rollup__person__month_end_lookback)

select * from month_end_keys

{%- endif %}
