-- Collapse payment retries to one row per order.
select
    order_id,
    count(*)                                                    as payment_attempts,
    count_if(payment_status = 'failed')                         as failed_attempts,
    boolor_agg(payment_status = 'succeeded')                    as is_paid,
    sum(iff(payment_status = 'succeeded', amount, 0))           as amount_paid,
    max_by(payment_method, attempt_number)                      as final_payment_method,
    max_by(payment_status, attempt_number)                      as final_payment_status,
    min(created_at)                                             as first_attempt_at,
    max(iff(payment_status = 'succeeded', created_at, null))    as paid_at
from {{ ref('stg_supabase__payments') }}
group by order_id
