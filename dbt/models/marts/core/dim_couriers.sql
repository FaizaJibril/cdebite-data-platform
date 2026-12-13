with shifts as (
    select
        courier_id,
        count(*)                                                                    as shifts_worked,
        round(sum(datediff('minute', shift_start_at, shift_end_at)) / 60.0, 1)      as hours_worked
    from {{ ref('stg_sheets__courier_shifts') }}
    group by courier_id
)

select
    c.courier_id,
    c.full_name,
    c.phone_number,
    c.city,
    c.vehicle_type,
    c.created_at,
    coalesce(s.shifts_worked, 0)  as shifts_worked,
    coalesce(s.hours_worked, 0)   as hours_worked
from {{ ref('stg_supabase__couriers') }} c
left join shifts s using (courier_id)
