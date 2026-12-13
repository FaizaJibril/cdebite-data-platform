with source as (
    select record, _copied_at from {{ source('raw', 'SHEETS_PROMOS') }}
)

select
    upper(trim(record:campaign_promo_id::string))   as campaign_promo_id,
    trim(record:campaign_name::string)              as campaign_name,
    upper(trim(record:promo_code::string))          as promo_code,     -- 'save20' -> 'SAVE20'
    {{ clean_category('record:discount_type') }}    as discount_type,
    {{ to_num('record:discount_value') }}           as discount_value,
    {{ to_num('record:min_order_subtotal') }}       as min_order_subtotal,
    {{ sheet_ts('record:start_date') }}::date       as start_date,
    {{ sheet_ts('record:end_date') }}::date         as end_date,
    case when upper(trim(record:target_city::string)) = 'ALL' then 'ALL'
         else {{ clean_city('record:target_city') }} end as target_city,
    _copied_at
from source
where record:promo_code is not null
{{ dedupe('promo_code', '_copied_at desc') }}
