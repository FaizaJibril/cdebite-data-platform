{{ config(
    materialized='incremental',
    unique_key='ping_id',
    incremental_strategy='merge',
    cluster_by=['pinged_at::date']
) }}

select
    ping_id,
    courier_id,
    order_id,
    pinged_at,
    received_at,
    datediff('second', pinged_at, received_at) as receive_lag_seconds,
    latitude,
    longitude,
    speed_kmh,
    heading_deg,
    accuracy_m,
    courier_status,
    battery_pct,
    _copied_at
from {{ ref('stg_events__gps_pings') }}
{% if is_incremental() %}
where _copied_at > (select coalesce(max(_copied_at), '1900-01-01'::timestamp_ntz) from {{ this }})
{% endif %}
