with source as (
    select record, _copied_at from {{ source('raw', 'SUPABASE_ORDER_ITEMS') }}
)

select
    {{ clean_id('record:order_item_id') }}        as order_item_id,
    {{ clean_id('record:order_id') }}             as order_id,
    trim(record:item_name::string)                as item_name,
    initcap(trim(record:item_category::string))   as item_category,
    try_to_number(record:quantity::string)        as quantity,
    {{ to_num('record:unit_price') }}             as unit_price,
    {{ to_num('record:line_total') }}             as line_total,
    {{ to_utc_ts('record:created_at') }}          as created_at,
    _copied_at
from source
{{ dedupe('order_item_id', '_copied_at desc') }}
