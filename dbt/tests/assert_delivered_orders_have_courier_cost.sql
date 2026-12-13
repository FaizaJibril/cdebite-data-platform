-- Every delivered order must carry a courier cost, otherwise its margin is overstated.
select order_id
from {{ ref('fct_orders') }}
where is_delivered and courier_cost is null
