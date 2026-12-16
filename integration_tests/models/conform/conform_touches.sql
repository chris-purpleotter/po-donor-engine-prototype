-- Fake client's touches, as a marketing export has them: its own words for the channel.
-- Traps: T03 is a mailing on the same day as D01's gift G002 (same-day gifts are neither before nor after it),
-- T04 is an event on D03's first gift day, T05 is on as_of, T06 is after as_of, T07's person isn't in people.
select
    TouchId                                                  as touch_id,
    ContactId                                                as person_id,
    cast(TouchDate as date)                                  as touch_date,
    case Kind
        when 'Email Send' then 'email'
        when 'Direct Mail' then 'mail'
        when 'Event Attended' then 'event'
        when 'Petition' then 'petition'
    end                                                      as touch_channel,
    case when Kind in ('Event Attended', 'Petition') then 'inbound' else 'outbound' end as direction,
    Campaign                                                 as campaign,
    'marketing_export'                                       as source_system,
    TouchId                                                  as source_record_id
from {{ ref('raw_touches') }}
