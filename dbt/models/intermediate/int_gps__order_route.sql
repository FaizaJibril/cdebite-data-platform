-- Distance a courier actually travelled per order, from consecutive GPS pings.
with ordered as (
    select
        order_id,
        courier_id,
        pinged_at,
        latitude,
        longitude,
        speed_kmh,
        lag(latitude)  over (partition by order_id order by pinged_at) as prev_lat,
        lag(longitude) over (partition by order_id order by pinged_at) as prev_lon
    from {{ ref('stg_events__gps_pings') }}
    where order_id is not null
      and accuracy_m <= 50          -- drop low-accuracy fixes that would inflate distance
)

select
    order_id,
    any_value(courier_id)                                          as courier_id,
    count(*)                                                       as gps_pings,
    min(pinged_at)                                                 as first_ping_at,
    max(pinged_at)                                                 as last_ping_at,
    round(sum(iff(prev_lat is null, 0, haversine(prev_lat, prev_lon, latitude, longitude))), 2) as route_distance_km,
    round(avg(speed_kmh), 1)                                       as avg_speed_kmh
from ordered
group by order_id
