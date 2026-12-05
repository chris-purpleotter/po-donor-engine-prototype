-- Hand-calculated pocore__experiment (as_of 2026-09-30, alpha 0.05 -> z 1.959964). Zero rows = pass.
-- ye_2024 (gave, 90 days from 2024-11-01 to 2025-01-30): contacted D01 (gave $75 on 2024-12-10), D03 (next gift
--   2025-11-20: no); held back D02, D05 (no gifts in the window). Rates 0.5 vs 0. Pooled p 0.25,
--   se sqrt(.25 * .75 * (1/2 + 1/2)) = 0.433013, margin 0.848686 -> range -0.348686 to 1.348686: no_difference.
--   Revenue per person 37.5 vs 0, extra 75. Gave before (365 days to 2024-11-01): D03 only -> 0.5 vs 0,
--   within the margin: balanced. Held back 2 of 4 = 50%: as intended. Trustworthy.
-- spring_2025 (gave, 30 days from 2025-01-01): D06 gave $60 on 2025-01-05, refunded 2025-01-20 -> gave = 1,
--   revenue 0. D08's grant (2025-03-15) is outside the window. Rates 1 vs 0, pooled 0.5,
--   se sqrt(.25 * 2) = 0.707107, margin 1.385904: no_difference. Nobody gave before: balanced (0 vs 0).
-- monthly_2026 (started_monthly, 90 days from 2026-08-15 = 2026-11-13 > as_of): not_finished, rates null.
--   Held back 50% vs 20% intended: not as intended, so not trustworthy. Gave before: D04 (2025-09-01) yes;
--   D10's $5,000 (2026-03-01) is the capital-campaign gift, not KPI-eligible, so no. 1 vs 0 with 1 person a
--   side is within the margin (1.385904): balanced.
-- planned_2027: configured, nobody assigned: 0 people, not_finished, checks null.
-- not_configured: assignments for a test that isn't in config are left out (no row).

with expected as (
    select 'ye_2024' as experiment_id, 2 as c_people, 2 as h_people, true as finished,
           0.5 as c_rate, 0.0 as h_rate, -0.348686 as low, 1.348686 as high, 'no_difference' as result,
           37.5 as c_rev, 0.0 as h_rev, 75.0 as extra, 0.5 as c_before, 0.0 as h_before,
           true as split_ok, true as balanced, true as trustworthy union all
    select 'spring_2025', 1, 1, true, 1.0, 0.0, -0.385904, 2.385904, 'no_difference',
           0.0, 0.0, 0.0, 0.0, 0.0, true, true, true union all
    select 'monthly_2026', 1, 1, false, null, null, null, null, 'not_finished',
           null, null, null, 1.0, 0.0, false, true, false union all
    select 'planned_2027', 0, 0, false, null, null, null, null, 'not_finished',
           null, null, null, null, null, null, null, null
),

actual as (select * from {{ ref('pocore__experiment') }})

select coalesce(expected.experiment_id, actual.experiment_id) as experiment_id
from expected
full outer join actual
    on actual.experiment_id = expected.experiment_id
where expected.experiment_id is null or actual.experiment_id is null
   or actual.contacted_people != expected.c_people or actual.held_back_people != expected.h_people
   or actual.is_finished != expected.finished
   or actual.result != expected.result
   {%- for a, e in [('contacted_rate', 'c_rate'), ('held_back_rate', 'h_rate'), ('difference_low', 'low'),
                    ('difference_high', 'high'), ('contacted_revenue_per_person', 'c_rev'),
                    ('held_back_revenue_per_person', 'h_rev'), ('extra_revenue', 'extra'),
                    ('contacted_gave_before_rate', 'c_before'), ('held_back_gave_before_rate', 'h_before')] %}
   or (actual.{{ a }} is null) != (expected.{{ e }} is null)
   or abs(coalesce(actual.{{ a }}, 0) - coalesce(expected.{{ e }}, 0)) > 0.00001
   {%- endfor %}
   {%- for a, e in [('is_split_as_intended', 'split_ok'), ('is_balanced', 'balanced'), ('is_trustworthy', 'trustworthy')] %}
   or (actual.{{ a }} is null) != (expected.{{ e }} is null)
   or coalesce(actual.{{ a }}, false) != coalesce(expected.{{ e }}, false)
   {%- endfor %}
