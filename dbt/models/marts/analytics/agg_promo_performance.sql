-- Do promos create repeat customers, or one-time discount hunters?
-- A promo user "repeats" if they place ANY later order after their first order with that code.
with promo_first_use as (
    select
        promo_code,
        user_id,
        min(placed_at) as first_promo_order_at
    from {{ ref('fct_orders') }}
    where used_promo
    group by 1, 2
),

later_orders as (
    select
        f.promo_code,
        f.user_id,
        count(o.order_id)                       as later_orders,
        count_if(o.promo_code is null)          as later_full_price_orders
    from promo_first_use f
    left join {{ ref('fct_orders') }} o
        on  o.user_id = f.user_id
        and o.placed_at > f.first_promo_order_at
        and not o.is_cancelled
    group by 1, 2
),

promo_orders as (
    select
        promo_code,
        count(*)                                         as orders,
        count_if(is_delivered)                           as delivered_orders,
        count_if(not is_promo_eligible)                  as ineligible_uses,
        sum(discount_amount)                             as total_discount,
        round(avg(subtotal_amount), 2)                   as avg_subtotal,
        sum(net_contribution_margin)                     as total_net_margin,
        round(avg(net_contribution_margin), 2)           as avg_net_margin_per_order
    from {{ ref('fct_orders') }}
    where used_promo
    group by 1
)

select
    p.promo_code,
    d.campaign_name,
    d.discount_type,
    d.discount_value,
    d.target_city,
    p.orders,
    p.delivered_orders,
    p.ineligible_uses,
    p.total_discount,
    p.avg_subtotal,
    p.total_net_margin,
    p.avg_net_margin_per_order,
    count(l.user_id)                                                   as unique_users,
    count_if(l.later_orders > 0)                                       as repeat_users,
    round(count_if(l.later_orders > 0) / nullif(count(l.user_id), 0), 4)            as repeat_rate,
    round(count_if(l.later_full_price_orders > 0) / nullif(count(l.user_id), 0), 4) as full_price_repeat_rate
from promo_orders p
left join {{ ref('dim_promos') }} d using (promo_code)
left join later_orders l using (promo_code)
group by all
