-- App -> checkout funnel: how many sessions reach each step, per day/platform/city.
with sessions as (
    select
        session_id,
        min(event_date)                                           as session_date,
        any_value(device_platform)                                as device_platform,
        any_value(city)                                           as city,
        boolor_agg(event_name = 'app_opened')                     as opened,
        boolor_agg(event_name = 'restaurant_viewed')              as viewed_restaurant,
        boolor_agg(event_name = 'item_added')                     as added_item,
        boolor_agg(event_name = 'checkout_started')               as started_checkout,
        boolor_agg(event_name = 'order_placed')                   as placed_order
    from {{ ref('fct_app_events') }}
    group by session_id
)

select
    session_date,
    device_platform,
    city,
    count(*)                        as sessions,
    count_if(opened)                as step1_app_opened,
    count_if(viewed_restaurant)     as step2_restaurant_viewed,
    count_if(added_item)            as step3_item_added,
    count_if(started_checkout)      as step4_checkout_started,
    count_if(placed_order)          as step5_order_placed,
    round(count_if(placed_order) / nullif(count_if(opened), 0), 4)              as overall_conversion,
    round(count_if(placed_order) / nullif(count_if(started_checkout), 0), 4)    as checkout_conversion
from sessions
group by all
