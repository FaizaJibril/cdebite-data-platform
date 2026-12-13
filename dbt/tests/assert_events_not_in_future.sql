select event_id, event_at
from {{ ref('fct_app_events') }}
where event_at > current_timestamp()::timestamp_ntz + interval '1 hour'
