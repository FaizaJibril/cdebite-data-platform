-- Grain: one row per order. The central fact for profitability and delivery analysis.
--
-- Net contribution margin (platform view, delivered orders only):
--     commission on subtotal + delivery fee
--   - promo discount (assumed funded by CDEBite)
--   - approved refunds
--   - courier cost (hourly rate x minutes engaged + peak bonus; see int_orders__courier_cost)
with orders as (
    select * from {{ ref('stg_supabase__orders') }}
),

restaurants as (
    select * from {{ ref('stg_supabase__restaurants') }}
),

promos as (
    select * from {{ ref('stg_sheets__promos') }}
),

joined as (
    select
        o.*,
        r.city                         as restaurant_city,
        r.cuisine_type,
        r.avg_prep_time_mins           as restaurant_avg_prep_mins,
        haversine(r.latitude, r.longitude, o.delivery_latitude, o.delivery_longitude) as straight_line_distance_km,

        p.payment_attempts,
        p.failed_attempts,
        p.is_paid,
        p.amount_paid,
        p.final_payment_method,

        c.contract_id,
        c.commission_pct,

        cc.shift_id,
        cc.is_within_rostered_shift,
        cc.courier_engaged_mins,
        cc.courier_cost,

        coalesce(rf.refund_approved_amount, 0) as refund_amount,
        coalesce(rf.refund_pending_amount, 0)  as refund_pending_amount,
        rf.refund_reasons,

        g.route_distance_km,
        g.avg_speed_kmh,

        pr.campaign_promo_id,
        pr.promo_code is not null
            and o.placed_at::date between pr.start_date and pr.end_date
            and (pr.target_city = 'ALL' or pr.target_city = r.city)
            and o.subtotal_amount >= pr.min_order_subtotal       as is_promo_eligible
    from orders o
    left join restaurants                              r  on o.restaurant_id = r.restaurant_id
    left join {{ ref('int_payments__order_summary') }} p  on o.order_id = p.order_id
    left join {{ ref('int_orders__commission') }}      c  on o.order_id = c.order_id
    left join {{ ref('int_orders__courier_cost') }}    cc on o.order_id = cc.order_id
    left join {{ ref('int_refunds__order_summary') }}  rf on o.order_id = rf.order_id
    left join {{ ref('int_gps__order_route') }}        g  on o.order_id = g.order_id
    left join promos                                   pr on o.promo_code = pr.promo_code
),

timings as (
    select
        *,
        round(datediff('second', placed_at, preparing_at) / 60.0, 1)     as accept_mins,
        round(datediff('second', preparing_at, picked_up_at) / 60.0, 1)  as prep_mins,
        round(datediff('second', picked_up_at, delivered_at) / 60.0, 1)  as transit_mins,
        round(datediff('second', placed_at, delivered_at) / 60.0, 1)     as total_delivery_mins
    from joined
)

select
    -- keys
    order_id,
    user_id,
    restaurant_id,
    courier_id,
    placed_at::date                                        as order_date,
    promo_code,
    campaign_promo_id,
    contract_id,
    shift_id,

    -- descriptors
    order_status,
    order_status = 'delivered'                             as is_delivered,
    order_status = 'cancelled'                             as is_cancelled,
    restaurant_city                                        as city,
    cuisine_type,
    final_payment_method                                   as payment_method,
    hour(placed_at)                                        as order_hour,
    hour(placed_at) in ({{ var('peak_hours') | join(', ') }}) as is_peak_hour,
    promo_code is not null                                 as used_promo,
    is_promo_eligible,

    -- timestamps
    placed_at, preparing_at, picked_up_at, delivered_at, cancelled_at,

    -- delivery performance
    accept_mins,
    prep_mins,
    transit_mins,
    total_delivery_mins,
    restaurant_avg_prep_mins,
    round(prep_mins - restaurant_avg_prep_mins, 1)         as prep_overrun_mins,
    total_delivery_mins > {{ var('late_delivery_threshold_mins') }} as is_late,
    case
        when total_delivery_mins is null
            or total_delivery_mins <= {{ var('late_delivery_threshold_mins') }} then null
        when prep_mins - restaurant_avg_prep_mins >= 10 then 'restaurant_prep'
        when transit_mins >= 35                            then 'courier_transit'
        when accept_mins >= 10                             then 'slow_acceptance'
        else 'combined'
    end                                                    as late_delay_driver,
    round(straight_line_distance_km, 2)                    as straight_line_distance_km,
    route_distance_km,
    avg_speed_kmh,
    is_within_rostered_shift,
    courier_engaged_mins,

    -- payments
    payment_attempts,
    failed_attempts,
    is_paid,
    amount_paid,

    -- money (EUR)
    subtotal_amount,
    delivery_fee,
    discount_amount,
    total_amount,
    commission_pct,
    round(subtotal_amount * commission_pct / 100, 2)       as commission_revenue,
    refund_amount,
    refund_pending_amount,
    refund_reasons,
    courier_cost,
    iff(order_status = 'delivered',
        round(subtotal_amount * commission_pct / 100, 2)
          + delivery_fee
          - discount_amount
          - refund_amount
          - coalesce(courier_cost, 0),
        null)                                              as net_contribution_margin
from timings
