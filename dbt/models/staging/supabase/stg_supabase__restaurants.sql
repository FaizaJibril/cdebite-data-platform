with source as (
    select record, _copied_at from {{ source('raw', 'SUPABASE_RESTAURANTS') }}
)

select
    {{ clean_id('record:restaurant_id') }}                    as restaurant_id,
    trim(record:restaurant_name::string)                      as restaurant_name,
    initcap(trim(record:cuisine_type::string))                as cuisine_type,
    {{ clean_city('record:city') }}                           as city,
    trim(record:street_address::string)                       as street_address,
    {{ to_num('record:latitude', 6) }}                        as latitude,
    {{ to_num('record:longitude', 6) }}                       as longitude,
    try_to_number(record:avg_prep_time_mins::string)          as avg_prep_time_mins,
    coalesce(try_to_boolean(record:is_active::string), false) as is_active,
    {{ to_utc_ts('record:created_at') }}                      as created_at,
    {{ to_utc_ts('record:updated_at') }}                      as updated_at,
    _copied_at
from source
{{ dedupe('restaurant_id', 'updated_at desc nulls last, _copied_at desc') }}
