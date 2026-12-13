-- GPS pings arrive with duplicate retries (same ping_id sent twice).
with source as (
    select record, _copied_at from {{ source('raw', 'EVENTS_DRIVER_GPS_PINGS') }}
)

select
    {{ clean_id('record:ping_id') }}                 as ping_id,
    {{ clean_id('record:courier_id') }}              as courier_id,
    {{ clean_id('record:order_id') }}                as order_id,
    {{ to_utc_ts('record:ping_timestamp') }}         as pinged_at,
    {{ to_utc_ts('record:received_at') }}            as received_at,
    {{ to_num('record:latitude', 6) }}               as latitude,
    {{ to_num('record:longitude', 6) }}              as longitude,
    {{ to_num('record:speed_kmh') }}                 as speed_kmh,
    {{ to_num('record:heading_deg') }}               as heading_deg,
    {{ to_num('record:accuracy_m') }}                as accuracy_m,
    {{ clean_category('record:courier_status') }}    as courier_status,
    try_to_number(record:battery_pct::string)        as battery_pct,
    record:_source_file::string                      as source_file,
    _copied_at
from source
{{ dedupe('ping_id', 'received_at asc nulls last, _copied_at asc') }}
