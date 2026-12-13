-- Courier cost per order:
--   shift base pay (hours x hourly rate) split evenly across the orders picked up in that shift
--   + peak bonus for orders placed during peak hours.
with shifts as (
    select
        *,
        datediff('minute', shift_start_at, shift_end_at) / 60.0 as shift_hours,
        datediff('minute', shift_start_at, shift_end_at) / 60.0 * base_hourly_rate as shift_base_pay
    from {{ ref('stg_sheets__courier_shifts') }}
),

orders_in_shift as (
    select
        o.order_id,
        o.placed_at,
        s.shift_id,
        s.shift_base_pay,
        s.peak_bonus_per_order,
        count(*) over (partition by s.shift_id) as orders_in_shift
    from {{ ref('stg_supabase__orders') }} o
    inner join shifts s
        on  o.courier_id = s.courier_id
        and o.picked_up_at >= s.shift_start_at
        and o.picked_up_at <  s.shift_end_at
    where o.picked_up_at is not null
    qualify row_number() over (partition by o.order_id order by s.shift_start_at) = 1
)

select
    order_id,
    shift_id,
    orders_in_shift,
    round(shift_base_pay / orders_in_shift, 2)                                       as courier_base_cost,
    iff(hour(placed_at) in ({{ var('peak_hours') | join(', ') }}), peak_bonus_per_order, 0) as courier_peak_bonus,
    round(shift_base_pay / orders_in_shift, 2)
      + iff(hour(placed_at) in ({{ var('peak_hours') | join(', ') }}), peak_bonus_per_order, 0) as courier_cost
from orders_in_shift
