-- Only APPROVED refunds cost money; pending ones are tracked separately.
select
    order_id,
    count(*)                                                  as refund_tickets,
    sum(iff(status = 'approved', refund_amount, 0))           as refund_approved_amount,
    sum(iff(status = 'pending', refund_amount, 0))            as refund_pending_amount,
    listagg(distinct reason, ', ') within group (order by reason) as refund_reasons
from {{ ref('stg_sheets__support_refunds') }}
group by order_id
