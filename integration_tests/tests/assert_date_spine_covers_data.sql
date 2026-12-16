-- Every date a semantic model can use falls inside pocore__entity__date (MetricFlow's time spine). Zero rows = pass.

with spine as (
    select min(date_day) as first_day, max(date_day) as last_day from {{ ref('pocore__entity__date') }}
),

used_dates as (
    select 'activity' as source, activity_date as used_date from {{ ref('pocore__event__activity') }}
    union all
    select 'spend', month from {{ ref('pocore__event__spend') }}
    union all
    select 'person created', cast(created_at as date) from {{ ref('pocore__entity__person') }}
)

select used_dates.source, used_dates.used_date
from used_dates
cross join spine
where used_dates.used_date < spine.first_day
   or used_dates.used_date > spine.last_day
