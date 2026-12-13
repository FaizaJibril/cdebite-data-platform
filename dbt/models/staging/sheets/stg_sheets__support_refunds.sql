with source as (
    select record, _copied_at from {{ source('raw', 'SHEETS_SUPPORT_REFUNDS') }}
)

select
    upper(trim(record:ticket_id::string))       as ticket_id,
    -- 220 tickets have ids like '#C2C37A5D-...' -> normalise so they join to orders
    {{ clean_id('record:order_id') }}           as order_id,
    {{ clean_category('record:reason') }}       as reason,
    {{ to_num('record:refund_amount') }}        as refund_amount,
    {{ clean_category('record:status') }}       as status,
    {{ sheet_ts('record:created_at') }}         as created_at,
    _copied_at
from source
where record:ticket_id is not null
{{ dedupe('ticket_id', '_copied_at desc') }}
