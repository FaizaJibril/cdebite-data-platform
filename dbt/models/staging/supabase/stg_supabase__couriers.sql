with source as (
    select record, _copied_at from {{ source('raw', 'SUPABASE_COURIERS') }}
)

select
    {{ clean_id('record:courier_id') }}                                       as courier_id,
    initcap(trim(record:full_name::string))                                   as full_name,
    nullif(regexp_replace(split_part(lower(record:phone_number::string), 'x', 1), '[^0-9+]', ''), '') as phone_number,
    {{ clean_city('record:city') }}                                           as city,
    {{ clean_category('record:vehicle_type') }}                               as vehicle_type,
    {{ to_utc_ts('record:created_at') }}                                      as created_at,
    _copied_at
from source
{{ dedupe('courier_id', '_copied_at desc') }}
