-- An approved refund larger than what the customer paid is a data error.
select order_id, refund_amount, total_amount
from {{ ref('fct_orders') }}
where refund_amount > total_amount + 0.01
