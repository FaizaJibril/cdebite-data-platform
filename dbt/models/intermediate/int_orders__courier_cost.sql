-- Courier cost per order, for EVERY order a courier picked up.
--
-- Finding: ~81% of deliveries happen outside the courier's rostered shifts in the
-- shift tracker (shifts start 08:00, orders run 24h). Allocating shift pay across
-- in-shift orders would leave most orders with zero courier cost and overstate margin.
-- So cost is time-based:
--     hourly rate x minutes engaged on the order (preparing_at -> delivered_at) / 60
--   + peak bonus if the order was placed in a peak hour.
-- The rate/bonus come from the matching shift when there is one, otherwise from the
-- courier's usual (median) terms. is_within_rostered_shift exposes the coverage gap.
with shifts as (
    select * from {{ ref('stg_sheets__courier_shifts') }}
),

courier_terms as (
    select
        courier_id,
        median(base_hourly_rate)     as usual_hourly_rate,
        median(peak_bonus_per_order) as usual_peak_bonus
    from shifts
    group by courier_id
),

orders as (
    select order_id, courier_id, placed_at, preparing_at, picked_up_at, delivered_at
    from {{ ref('stg_supabase__orders') }}
    where picked_up_at is not null
),

matched_shift as (
    select
        o.order_id,
        s.shift_id,
        s.base_hourly_rate,
        s.peak_bonus_per_order
    from orders o
    inner join shifts s
        on  o.courier_id = s.courier_id
        and o.picked_up_at >= s.shift_start_at
        and o.picked_up_at <  s.shift_end_at
    qualify row_number() over (partition by o.order_id order by s.shift_start_at) = 1
),

costed as (
    select
        o.order_id,
        m.shift_id,
        m.shift_id is not null                                          as is_within_rostered_shift,
        coalesce(m.base_hourly_rate, t.usual_hourly_rate)               as hourly_rate,
        coalesce(m.peak_bonus_per_order, t.usual_peak_bonus)            as peak_bonus_rate,
        datediff('second', coalesce(o.preparing_at, o.placed_at),
                 coalesce(o.delivered_at, o.picked_up_at)) / 60.0       as engaged_mins,
        hour(o.placed_at) in ({{ var('peak_hours') | join(', ') }})     as is_peak_hour
    from orders o
    left join matched_shift m on o.order_id = m.order_id
    left join courier_terms t on o.courier_id = t.courier_id
)

select
    order_id,
    shift_id,
    is_within_rostered_shift,
    hourly_rate,
    round(engaged_mins, 1)                                              as courier_engaged_mins,
    round(hourly_rate * engaged_mins / 60, 2)                           as courier_base_cost,
    iff(is_peak_hour, peak_bonus_rate, 0)                               as courier_peak_bonus,
    round(hourly_rate * engaged_mins / 60, 2) + iff(is_peak_hour, peak_bonus_rate, 0) as courier_cost
from costed
