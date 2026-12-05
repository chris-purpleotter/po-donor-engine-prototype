{{ config(enabled=po_core.pocore_client_config__module_enabled('cohort')) }}

-- Hand-calculated pocore__channel__payback (as_of = 2026-09-30, calendar years). Zero rows = pass.
-- Paid donors (assert_spend_allocation): D01 Web 2023 cost 10; D02 Direct Mail 2023 cost 80;
-- D04, D06 Web 2025 cost 150 each; D05 Face to Face 2026 cost 30.
--   Web 2023 (D01): $50 on 2023-01-15 (month 1), $75 on 2024-12-10 (before 2024-12-15 -> month 23).
--     raised 3/6/12m 50, 24m 125; paid back in month 1 (50 >= 10). Finished to month 44
--     (2023-01-15 + 44 months = 2026-09-15; + 45 = 2026-10-15 is after as_of).
--   Direct Mail 2023 (D02): $25 only (the 2026-10-05 pledge is after as_of and not eligible). Never paid
--     back. Finished to month 42 (2023-03-02 + 43 months = 2026-10-02).
--   Web 2025 (D04 $40; D06 $60 refunded in the same month): 2 donors, $40 -> 20 per donor; cost 150.
--     Last first gift 2025-09-01: finished to month 13, so 24m is null (not every donor has reached it).
--   Face to Face 2026 (D05): $20 on Jul 1, Aug 1, Sep 1 -> months 1, 2, 3. Cost 30: 40 >= 30 in month 2.
--     Finished to month 3: 3m = 60, 6m null.

with expected as (
    select 'Web' as acquisition_channel, 2023 as recruiting_year, 1 as new_donors, 10.0 as cost,
           50.0 as r3, 50.0 as r6, 50.0 as r12, 125.0 as r24, 1 as payback, 44 as finished union all
    select 'Direct Mail', 2023, 1, 80.0,  25.0, 25.0, 25.0, 25.0, null, 42 union all
    select 'Web',         2025, 2, 150.0, 20.0, 20.0, 20.0, null, null, 13 union all
    select 'Face to Face', 2026, 1, 30.0, 60.0, null, null, null, 2,    3
),

actual as (select * from {{ ref('pocore__channel__payback') }})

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
