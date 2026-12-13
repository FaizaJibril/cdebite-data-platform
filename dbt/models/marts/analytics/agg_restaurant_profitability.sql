select
    f.restaurant_id,
    r.restaurant_name,
    r.cuisine_type,
    r.city,
    count(*)                                            as orders,
    count_if(f.is_delivered)                            as delivered_orders,
    sum(iff(f.is_delivered, f.subtotal_amount, 0))      as gross_merchandise_value,
    sum(f.commission_revenue)                           as commission_revenue,
    sum(f.refund_amount)                                as refunds,
    sum(f.net_contribution_margin)                      as net_contribution_margin,
    round(avg(f.net_contribution_margin), 2)            as avg_margin_per_order,
    round(count_if(f.is_late) / nullif(count_if(f.is_delivered), 0), 4) as late_rate,
    round(avg(f.prep_overrun_mins), 1)                  as avg_prep_overrun_mins
from {{ ref('fct_orders') }} f
inner join {{ ref('dim_restaurants') }} r using (restaurant_id)
group by all
