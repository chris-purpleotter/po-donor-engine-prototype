-- Fake client's conform model: raw CRM-style donors -> canonical shape.
-- In a real client this is where the per-client translation work lives.

select
    Id                                   as person_id,       -- household grain
    cast(CreatedDate as date)            as created_at,
    MailingState                         as region,
    LeadSource                           as acquisition_channel,
    -- reporting groups for the channels (one group per channel)
    case
        when LeadSource is null then 'Not recorded'
        when LeadSource = 'Web' then 'Online'
        when LeadSource = 'Direct Mail' then 'Mail'
        when LeadSource in ('Event', 'Face to Face') then 'In person'
        when LeadSource = 'Petition' then 'Sign-ups'
        else 'Other'
    end                                  as acquisition_channel_group,
    Theme                                as acquisition_theme,
    case RecordType
        when 'Organization' then 'organization'
        else 'individual'
    end                                  as person_type,
    -- households: D01 and D02 share one; everyone else is left blank, so the engine uses their person_id
    case when Id in ('D01', 'D02') then 'H01' end as household_id,
    coalesce(Deceased, false)            as is_deceased,
    -- the client's own column: segment rules and the report name it directly
    coalesce(BoardMember, false)         as is_board_member,
    -- the client's own band from a CRM field, written here (no engine config). Just a label: cost per new
    -- donor always comes from spend.
    case
        when AcquisitionCost is null then 'Not recorded'
        when AcquisitionCost < 20 then 'Under $20'
        else '$20+'
    end                                  as acquisition_cost_band,
    -- lineage: where each record came from
    'test_crm'                           as source_system,
    Id                                   as source_record_id
from {{ ref('raw_donors') }}
