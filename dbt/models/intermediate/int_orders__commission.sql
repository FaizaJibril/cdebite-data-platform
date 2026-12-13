-- The commission rate that applied ON THE DAY each order was placed.
-- Contracts change over time (e.g. one ends 2026-10-16, the next starts 2026-10-17),
-- so we join on DATE ranges: comparing raw timestamps would leave every order placed
-- during 16 Oct without a contract.
select
    o.order_id,
    c.contract_id,
    c.commission_pct
from {{ ref('stg_supabase__orders') }} o
inner join {{ ref('stg_sheets__commission_contracts') }} c
    on  o.restaurant_id = c.restaurant_id
    and o.placed_at::date >= c.effective_from
    and o.placed_at::date <= coalesce(c.effective_to, '9999-12-31'::date)
qualify row_number() over (partition by o.order_id order by c.effective_from desc) = 1
