select
    i.order_item_id,
    i.order_id,
    o.restaurant_id,
    o.placed_at::date as order_date,
    i.item_name,
    i.item_category,
    i.quantity,
    i.unit_price,
    i.line_total
from {{ ref('stg_supabase__order_items') }} i
inner join {{ ref('stg_supabase__orders') }} o using (order_id)
