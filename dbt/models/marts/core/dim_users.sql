with orders as (
    select
        user_id,
        min(placed_at)                              as first_order_at,
        max(placed_at)                              as last_order_at,
        count(*)                                    as lifetime_orders,
        count_if(order_status = 'delivered')        as lifetime_delivered_orders,
        sum(iff(order_status = 'delivered', total_amount, 0)) as lifetime_spend
    from {{ ref('stg_supabase__orders') }}
    group by user_id
)

select
    u.user_id,
    u.full_name,
    u.email,
    u.phone_number,
    u.city,
    u.account_status,
    u.signup_at,
    o.first_order_at,
    o.last_order_at,
    coalesce(o.lifetime_orders, 0)            as lifetime_orders,
    coalesce(o.lifetime_delivered_orders, 0)  as lifetime_delivered_orders,
    coalesce(o.lifetime_spend, 0)             as lifetime_spend,
    case
        when o.lifetime_orders is null then 'never_ordered'
        when o.lifetime_orders = 1     then 'one_time'
        when o.lifetime_orders <= 5    then 'occasional'
        else 'frequent'
    end                                       as customer_segment
from {{ ref('stg_supabase__users') }} u
left join orders o using (user_id)
