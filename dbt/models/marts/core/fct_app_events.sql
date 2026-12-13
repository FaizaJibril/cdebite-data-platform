-- Incremental: each run only processes events copied into RAW since the last run,
-- and MERGEs on event_id so a re-run never creates duplicates.
{{ config(
    materialized='incremental',
    unique_key='event_id',
    incremental_strategy='merge',
    cluster_by=['event_at::date']
) }}

select
    event_id,
    session_id,
    user_id,
    order_id,
    restaurant_id,
    event_name,
    event_at,
    event_at::date as event_date,
    ingested_at,
    ingestion_lag_seconds,
    promo_code,
    device_platform,
    app_version,
    city,
    cart_value,
    item_count,
    event_properties,
    _copied_at
from {{ ref('stg_events__app_events') }}
{% if is_incremental() %}
where _copied_at > (select coalesce(max(_copied_at), '1900-01-01'::timestamp_ntz) from {{ this }})
{% endif %}
