-- Touches on the spine (pocore__event__activity), by hand (as_of 2026-09-30). Returns failing rows.
--   T06 (after as_of) and T07 (person not in people) are not on it; T01-T05 are.
--   D01: gifts 2023-01-15 and 2024-12-10.
--     T01 email 2024-11-05: email 1, last gift 2023-01-15 (660 days), next gift 2024-12-10 (35 days), observed 694
--     T02 email 2024-11-20: email 2, previous email 2024-11-05 (15 days), next gift 35 - 15 = 20 days
--     T03 mail 2024-12-10, the day of G002: mail 1, last gift 2023-01-15 (695 days), no next gift (same day is
--         not after it, and D01 gave nothing later)
--   D03: T04 event 2024-06-10, the day of the first gift: no last gift, next gift 2025-11-20 (528 days)
--   D02: T05 petition 2026-09-30 = as_of: last gift 2023-03-02 (1308 days), next gift after as_of not seen, observed 0
with

touch_rows as (
    select * from {{ ref('pocore__event__activity') }}
    where activity_type in ('email', 'mail', 'call', 'sms', 'event', 'petition')
),

expected as (
    select 'email:T01' as activity_id, 'email' as activity_type, 1 as activity_number, cast(null as integer) as days_since_previous_same_type, 660 as days_since_last_gift, 35 as days_to_next_gift, 694 as days_observed
    union all select 'email:T02', 'email', 2, 15, 675, 20, 679
    union all select 'mail:T03', 'mail', 1, null, 695, null, 659
    union all select 'event:T04', 'event', 1, null, null, 528, 842
    union all select 'petition:T05', 'petition', 1, null, 1308, null, 0
)

select coalesce(expected.activity_id, touch_rows.activity_id) as activity_id, 'touch spine values' as problem
from expected
full outer join touch_rows on touch_rows.activity_id = expected.activity_id
where touch_rows.activity_id is null
   or expected.activity_id is null
   or touch_rows.activity_type <> expected.activity_type
   or touch_rows.amount is not null
   or touch_rows.activity_number <> expected.activity_number
   or coalesce(touch_rows.days_since_previous_same_type, -1) <> coalesce(expected.days_since_previous_same_type, -1)
   or coalesce(touch_rows.days_since_last_gift, -1) <> coalesce(expected.days_since_last_gift, -1)
   or coalesce(touch_rows.days_to_next_gift, -1) <> coalesce(expected.days_to_next_gift, -1)
   or touch_rows.days_observed <> expected.days_observed
