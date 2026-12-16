-- Each recurring schedule has at most one first payment (same-day ties go to the lowest gift_id). Zero rows = pass.
select recurring_schedule_id, count(*) as first_payments
from {{ ref('pocore__event__gift') }}
where is_first_recurring_payment
group by recurring_schedule_id
having count(*) > 1
