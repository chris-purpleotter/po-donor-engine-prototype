-- Contact pressure on pocore__snapshot__person_month_end, by hand. Returns failing rows.
-- D01 emails 2024-11-05 and 2024-11-20, mail 2024-12-10. Email covered from 2024-01-01 (setting); mail from its
-- first touch, 2024-12-10. A 3-month count needs its window (first of the month 2 months back) on or after
-- coverage; a 12-month count, the first of the month 11 months back.
--   2024-10-31  email 3m 0 (Aug-Oct covered), 12m null (window starts 2023-11-01), no email yet; mail all null
--   2024-11-30  email 3m 2, 12m null (2023-12-01), 10 days since; mail all null (before 2024-12-10)
--   2024-12-31  email 3m 2, 12m 2 (window starts 2024-01-01 = coverage), 41 days; mail 3m null (2024-10-01), 21 days
--   2025-02-28  email 3m 0, 12m 2, 100 days; mail 3m null (2024-12-01 is before 2024-12-10), 80 days
--   2025-03-31  email 3m 0, 12m 2, 131 days; mail 3m 0 (Jan-Mar 2025 is covered; the mailing was in December), 111 days
-- D03 event 2024-06-10 (event covered from that day): 2024-06-30 20 days since, 3m null (2024-04-01).
-- D02 petition 2026-09-30 (= as_of, petition covered from that day): 0 days since.
with

month_end as (select * from {{ ref('pocore__snapshot__person_month_end') }}),

expected as (
    select 'D01' as person_id, cast('2024-10-31' as date) as month_end_date,
           0 as email_count_3m, cast(null as integer) as email_count_12m, cast(null as integer) as days_since_last_email,
           cast(null as integer) as mail_count_3m, cast(null as integer) as days_since_last_mail
    union all select 'D01', cast('2024-11-30' as date), 2, null, 10, null, null
    union all select 'D01', cast('2024-12-31' as date), 2, 2, 41, null, 21
    union all select 'D01', cast('2025-02-28' as date), 0, 2, 100, null, 80
    union all select 'D01', cast('2025-03-31' as date), 0, 2, 131, 0, 111
),

d01_mismatch as (
    select expected.person_id, expected.month_end_date
    from expected
    left join month_end
        on month_end.person_id = expected.person_id and month_end.month_end_date = expected.month_end_date
    where month_end.person_id is null
       or coalesce(month_end.email_count_3m, -1) <> coalesce(expected.email_count_3m, -1)
       or coalesce(month_end.email_count_12m, -1) <> coalesce(expected.email_count_12m, -1)
       or coalesce(month_end.days_since_last_email, -1) <> coalesce(expected.days_since_last_email, -1)
       or coalesce(month_end.mail_count_3m, -1) <> coalesce(expected.mail_count_3m, -1)
       or coalesce(month_end.days_since_last_mail, -1) <> coalesce(expected.days_since_last_mail, -1)
),

other_mismatch as (
    select person_id, month_end_date from month_end
    where (person_id = 'D03' and month_end_date = cast('2024-06-30' as date)
           and (coalesce(days_since_last_event, -1) <> 20 or event_count_3m is not null))
       or (person_id = 'D02' and month_end_date = cast('2026-09-30' as date)
           and coalesce(days_since_last_petition, -1) <> 0)
)

select * from d01_mismatch
union all
select * from other_mismatch
