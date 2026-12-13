select
    r.restaurant_id,
    r.restaurant_name,
    r.cuisine_type,
    r.city,
    r.street_address,
    r.latitude,
    r.longitude,
    r.avg_prep_time_mins,
    r.is_active,
    c.commission_pct      as current_commission_pct,
    c.contract_id         as current_contract_id,
    r.created_at
from {{ ref('stg_supabase__restaurants') }} r
left join {{ ref('stg_sheets__commission_contracts') }} c
    on r.restaurant_id = c.restaurant_id and c.is_current
