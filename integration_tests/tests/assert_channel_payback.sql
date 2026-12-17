{{ config(tags=['calendar_fiscal_year']) }}
-- Hand-calculated pocore__cohort__channel_payback (as_of = 2026-09-30, calendar years). Zero rows = pass.
-- Paid donors (assert_spend_allocation): D02 Direct Mail 2023 cost 80; D04, D06 Web 2025 cost 150 each;
-- D05 Face to Face 2026 cost 500. D01 (Web 2023) has no cost (no Web spend in 2023), so no row.
--   Direct Mail 2023 (D02): $25 only (the 2026-10-05 pledge is after as_of and not eligible). Never paid
--     back. Finished to month 42 (2023-03-02 + 43 months = 2026-10-02).
--   Web 2025 (D04 $40; D06 $60 refunded in the same month): 2 donors, $40 -> 20 per donor; cost 150.
--     Last first gift 2025-09-01: finished to month 13, so 24m is null (not every donor has reached it).
--   Face to Face 2026 (D05): $20 on Jul 1, Aug 1, Sep 1 -> months 1, 2, 3. Cost 500: not paid back by
--     month 3 (60 < 500). Finished to month 3: 3m = 60, 6m null.

with expected as (
    select 'Direct Mail' as acquisition_channel, 2023 as recruiting_year, 1 as new_donors, 80.0 as cost,
           25.0 as r3, 25.0 as r6, 25.0 as r12, 25.0 as r24, cast(null as integer) as payback, 42 as finished union all
    select 'Web',         2025, 2, 150.0, 20.0, 20.0, 20.0, null, null, 13 union all
    select 'Face to Face', 2026, 1, 500.0, 60.0, null, null, null, null, 3
),

actual as (select * from {{ ref('pocore__cohort__channel_payback') }})

select coalesce(expected.acquisition_channel, actual.acquisition_channel) as acquisition_channel,
       coalesce(expected.recruiting_year, actual.recruiting_year) as recruiting_year
from expected
full outer join actual
    on  actual.acquisition_channel = expected.acquisition_channel
    and actual.recruiting_year     = expected.recruiting_year
where expected.acquisition_channel is null or actual.acquisition_channel is null
   or actual.new_donors != expected.new_donors
   or abs(actual.cost_per_new_donor - expected.cost) > 0.001
   or (actual.raised_per_donor_3m is null)  != (expected.r3 is null)  or abs(coalesce(actual.raised_per_donor_3m, 0)  - coalesce(expected.r3, 0))  > 0.001
   or (actual.raised_per_donor_6m is null)  != (expected.r6 is null)  or abs(coalesce(actual.raised_per_donor_6m, 0)  - coalesce(expected.r6, 0))  > 0.001
   or (actual.raised_per_donor_12m is null) != (expected.r12 is null) or abs(coalesce(actual.raised_per_donor_12m, 0) - coalesce(expected.r12, 0)) > 0.001
   or (actual.raised_per_donor_24m is null) != (expected.r24 is null) or abs(coalesce(actual.raised_per_donor_24m, 0) - coalesce(expected.r24, 0)) > 0.001
   or (actual.payback_months is null) != (expected.payback is null) or coalesce(actual.payback_months, -1) != coalesce(expected.payback, -1)
   or actual.months_finished != expected.finished
   -- return per $1 = raised / cost wherever raised is finished; 36 months: only Direct Mail 2023 (finished to 42)
   or (actual.return_per_dollar_12m is null) != (expected.r12 is null)
   or abs(coalesce(actual.return_per_dollar_12m, 0) - coalesce(expected.r12 / expected.cost, 0)) > 0.0001
   or abs(coalesce(actual.return_per_dollar_3m, 0) - coalesce(expected.r3 / expected.cost, 0)) > 0.0001
   or (actual.raised_per_donor_36m is null) != (expected.acquisition_channel != 'Direct Mail')
   or (actual.return_per_dollar_36m is null) != (expected.acquisition_channel != 'Direct Mail')
   or abs(coalesce(actual.return_per_dollar_36m, 0) - case when expected.acquisition_channel = 'Direct Mail' then 25.0 / 80 else 0 end) > 0.0001
