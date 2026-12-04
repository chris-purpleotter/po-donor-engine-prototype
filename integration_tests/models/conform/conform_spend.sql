-- Fake client's spend export: a ledger by month and channel, vendor where the invoice gave one.
select
    cast(Month as date)        as month,
    Channel                    as channel,
    Vendor                     as vendor,
    cast(Amount as double)     as amount
from {{ ref('raw_spend') }}
