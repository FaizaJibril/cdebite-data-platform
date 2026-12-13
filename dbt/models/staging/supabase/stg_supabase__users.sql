with source as (
    select record, _copied_at from {{ source('raw', 'SUPABASE_USERS') }}
)

select
    {{ clean_id('record:user_id') }}                                          as user_id,
    initcap(trim(record:full_name::string))                                   as full_name,
    lower(trim(record:email::string))                                         as email,
    -- '(534)272-8395x167' -> phone '5342728395', extension '167'
    nullif(regexp_replace(split_part(lower(record:phone_number::string), 'x', 1), '[^0-9+]', ''), '') as phone_number,
    nullif(split_part(lower(record:phone_number::string), 'x', 2), '')        as phone_extension,
    {{ clean_city('record:city') }}                                           as city,
    {{ clean_category('record:account_status') }}                             as account_status,
    {{ to_utc_ts('record:signup_at') }}                                       as signup_at,
    {{ to_utc_ts('record:updated_at') }}                                      as updated_at,
    _copied_at
from source
{{ dedupe('user_id', 'updated_at desc nulls last, _copied_at desc') }}
