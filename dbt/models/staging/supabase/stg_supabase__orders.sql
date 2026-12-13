with source as (
    select record, _copied_at from {{ source('raw', 'SUPABASE_ORDERS') }}
)

select
    {{ clean_id('record:order_id') }}                         as order_id,
    {{ clean_id('record:user_id') }}                          as user_id,
    {{ clean_id('record:restaurant_id') }}                    as restaurant_id,
    {{ clean_id('record:courier_id') }}                       as courier_id,
    -- 'vip25' and 'VIP25' are the same promo
    nullif(upper(trim(record:promo_code::string)), '')        as promo_code,
    {{ clean_category('record:order_status') }}               as order_status,
    {{ to_num('record:delivery_latitude', 6) }}               as delivery_latitude,
    {{ to_num('record:delivery_longitude', 6) }}              as delivery_longitude,
    coalesce({{ to_num('record:subtotal_amount') }}, 0)       as subtotal_amount,
    coalesce({{ to_num('record:delivery_fee') }}, 0)          as delivery_fee,
    coalesce({{ to_num('record:discount_amount') }}, 0)       as discount_amount,
    coalesce({{ to_num('record:total_amount') }}, 0)          as total_amount,
    {{ to_utc_ts('record:placed_at') }}                       as placed_at,
    {{ to_utc_ts('record:preparing_at') }}                    as preparing_at,
    {{ to_utc_ts('record:picked_up_at') }}                    as picked_up_at,
    {{ to_utc_ts('record:delivered_at') }}                    as delivered_at,
    {{ to_utc_ts('record:cancelled_at') }}                    as cancelled_at,
    {{ to_utc_ts('record:updated_at') }}                      as updated_at,
    _copied_at
from source
{{ dedupe('order_id', 'updated_at desc nulls last, _copied_at desc') }}
