with source as (
    select record, _copied_at from {{ source('raw', 'SHEETS_COMMISSION_CONTRACTS') }}
),

typed as (
    select
        upper(trim(record:contract_id::string))           as contract_id,
        {{ clean_id('record:restaurant_id') }}            as restaurant_id,
        trim(record:restaurant_name::string)              as restaurant_name,
        {{ to_num('record:commission_pct', 4) }}          as commission_raw,
        {{ to_num('record:onboarding_fee') }}             as onboarding_fee,
        {{ sheet_ts('record:effective_from') }}::date     as effective_from,
        -- '2099-12-31' is the sheet's way of saying "still active"
        nullif({{ sheet_ts('record:effective_to') }}::date, '2099-12-31'::date) as effective_to,
        _copied_at
    from source
    where record:contract_id is not null
)

select
    contract_id,
    restaurant_id,
    restaurant_name,
    -- accept both 20 and 0.20 for "20%"
    iff(commission_raw <= 1, commission_raw * 100, commission_raw)::number(6, 2) as commission_pct,
    onboarding_fee,
    effective_from,
    effective_to,
    effective_to is null as is_current,
    _copied_at
from typed
{{ dedupe('contract_id', '_copied_at desc') }}
