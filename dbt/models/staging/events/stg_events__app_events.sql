with source as (
    select record, _copied_at from {{ source('raw', 'EVENTS_APP_EVENTS') }}
),

parsed as (
    select
        {{ clean_id('record:event_id') }}                    as event_id,
        {{ clean_id('record:session_id') }}                  as session_id,
        {{ clean_id('record:user_id') }}                     as user_id,
        {{ clean_id('record:order_id') }}                    as order_id,
        {{ clean_id('record:restaurant_id') }}               as restaurant_id,
        {{ clean_category('record:event_name') }}            as event_name,
        {{ to_utc_ts('record:event_timestamp') }}            as event_at,
        {{ to_utc_ts('record:ingested_at') }}                as ingested_at,
        nullif(upper(trim(record:promo_code::string)), '')   as promo_code,
        {{ clean_category('record:device_platform') }}       as device_platform,
        trim(record:app_version::string)                     as app_version,
        {{ clean_city('record:city') }}                      as city,
        -- nested JSON -> typed columns (raw JSON kept for anything new)
        try_parse_json(record:event_properties::string)      as event_properties,
        record:_source_file::string                          as source_file,
        _copied_at
    from source
)

select
    *,
    {{ to_num('event_properties:cart_value') }}              as cart_value,
    try_to_number(event_properties:item_count::string)       as item_count,
    datediff('second', event_at, ingested_at)                as ingestion_lag_seconds
from parsed
-- duplicate deliveries of the same event: keep the first ingestion
{{ dedupe('event_id', 'ingested_at asc nulls last, _copied_at asc') }}
