-- Fake client's test lists, as a mailing tool exports them: its own words for the two sides.
select
    TestId                                                           as experiment_id,
    ContactId                                                        as person_id,
    case Side when 'Mailed new letter' then 'test' when 'Control' then 'control' end as arm,
    cast(ListDate as date)                                           as assigned_date
from {{ ref('raw_test_assignments') }}
