-- One row per payment ATTEMPT. Retries (attempt_number > 1) are kept here and
-- summarised per order in int_payments__order_summary.
with source as (
    select record, _copied_at from {{ source('raw', 'SUPABASE_PAYMENTS') }}
)

select
    {{ clean_id('record:payment_id') }}               as payment_id,
    {{ clean_id('record:order_id') }}                 as order_id,
    {{ clean_category('record:payment_method') }}     as payment_method,
    {{ clean_category('record:payment_status') }}     as payment_status,
    {{ to_num('record:amount') }}                     as amount,
    upper(trim(record:currency::string))              as currency,
    trim(record:provider_txn_ref::string)             as provider_txn_ref,
    try_to_number(record:attempt_number::string)      as attempt_number,
    {{ to_utc_ts('record:created_at') }}              as created_at,
    {{ to_utc_ts('record:updated_at') }}              as updated_at,
    _copied_at
from source
{{ dedupe('payment_id', 'updated_at desc nulls last, _copied_at desc') }}
