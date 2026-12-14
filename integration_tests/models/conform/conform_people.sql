-- Fake client's conform model: raw CRM-style donors -> canonical shape.
-- In a real client this is where the per-client translation work lives.

select
    Id                                   as person_id,       -- household grain (D2)
    cast(CreatedDate as date)            as created_at,
    MailingState                         as region,
    LeadSource                           as acquisition_channel,
    Theme                                as acquisition_theme,
    case RecordType
        when 'Organization' then 'organization'
        else 'individual'
    end                                  as person_type,
    coalesce(Deceased, false)            as is_deceased,
    -- the client's own column: segment rules and the report name it directly
    coalesce(BoardMember, false)         as is_board_member,
    -- optional contract column: the client's own per-person recruitment cost
    cast(AcquisitionCost as double)      as acquisition_cost,
    -- the client's own band, written here (no engine config)
    case
        when AcquisitionCost is null then 'Not recorded'
        when AcquisitionCost < 20 then 'Under $20'
        else '$20+'
    end                                  as acquisition_cost_band,
    -- lineage (v0.4.0): where each record came from
    'test_crm'                           as source_system,
    Id                                   as source_record_id
from {{ ref('raw_donors') }}
