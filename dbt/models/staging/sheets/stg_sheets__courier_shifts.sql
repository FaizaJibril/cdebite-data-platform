with source as (
    select record, _copied_at from {{ source('raw', 'SHEETS_COURIER_SHIFTS') }}
)

select
    upper(trim(record:shift_id::string))           as shift_id,
    {{ clean_id('record:courier_id') }}            as courier_id,
    {{ clean_city('record:city') }}                as city,
    {{ clean_category('record:vehicle_type') }}    as vehicle_type,
    {{ sheet_ts('record:shift_start_ts') }}        as shift_start_at,
    {{ sheet_ts('record:shift_end_ts') }}          as shift_end_at,
    {{ to_num('record:base_hourly_rate') }}        as base_hourly_rate,
    {{ to_num('record:peak_bonus_per_order') }}    as peak_bonus_per_order,
    _copied_at
from source
where record:shift_id is not null
-- sheets are full snapshots: keep the latest snapshot of each row
{{ dedupe('shift_id', '_copied_at desc') }}
