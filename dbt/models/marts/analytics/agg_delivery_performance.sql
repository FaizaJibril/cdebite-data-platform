-- Where do delays come from? By day, city, cuisine and hour.
select
    order_date,
    city,
    cuisine_type,
    order_hour,
    is_peak_hour,
    count(*)                                                         as orders,
    count_if(is_delivered)                                           as delivered_orders,
    count_if(is_cancelled)                                           as cancelled_orders,
    count_if(is_late)                                                as late_orders,
    round(count_if(is_late) / nullif(count_if(is_delivered), 0), 4)  as late_rate,
    round(avg(accept_mins), 1)                                       as avg_accept_mins,
    round(avg(prep_mins), 1)                                         as avg_prep_mins,
    round(avg(prep_overrun_mins), 1)                                 as avg_prep_overrun_mins,
    round(avg(transit_mins), 1)                                      as avg_transit_mins,
    round(avg(total_delivery_mins), 1)                               as avg_total_delivery_mins,
    count_if(late_delay_driver = 'restaurant_prep')                  as late_due_to_restaurant,
    count_if(late_delay_driver = 'courier_transit')                  as late_due_to_courier,
    count_if(late_delay_driver = 'slow_acceptance')                  as late_due_to_acceptance,
    count_if(late_delay_driver = 'combined')                         as late_combined,
    count_if(is_delivered and not is_within_rostered_shift)          as deliveries_outside_rostered_shift
from {{ ref('fct_orders') }}
group by all
