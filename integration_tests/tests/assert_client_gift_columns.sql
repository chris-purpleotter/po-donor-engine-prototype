-- The client's own gift column (conform_gifts.campaign_code) is copied, unchanged, onto pocore__gift.
-- Zero rows = pass.
select pocore__gift.gift_id
from {{ ref('pocore__gift') }} as pocore__gift
inner join {{ ref('conform_gifts') }} as conform_gifts
    on cast(conform_gifts.gift_id as {{ dbt.type_string() }}) = pocore__gift.gift_id
where pocore__gift.campaign_code is distinct from conform_gifts.campaign_code
