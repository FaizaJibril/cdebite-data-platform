{# Reusable cleaning helpers, so every model treats messy values the same way. #}

{# Any timestamp string (with or without offset) -> UTC TIMESTAMP_NTZ. Bad values -> NULL. #}
{% macro to_utc_ts(col) -%}
    convert_timezone('UTC', try_to_timestamp_tz(nullif(trim({{ col }}::string), '')))::timestamp_ntz
{%- endmacro %}

{# Google Sheets dates may arrive ISO or locale-formatted. Try the known formats in order. #}
{% macro sheet_ts(col) -%}
    coalesce(
        try_to_timestamp_ntz(trim({{ col }}::string)),
        try_to_timestamp_ntz(trim({{ col }}::string), 'YYYY-MM-DD HH24:MI:SS'),
        try_to_timestamp_ntz(trim({{ col }}::string), 'DD/MM/YYYY HH24:MI:SS'),
        try_to_timestamp_ntz(trim({{ col }}::string), 'DD/MM/YYYY'),
        try_to_timestamp_ntz(trim({{ col }}::string), 'MM/DD/YYYY HH24:MI:SS'),
        try_to_timestamp_ntz(trim({{ col }}::string), 'MM/DD/YYYY')
    )
{%- endmacro %}

{# '€1,234.50' / ' 15% ' / '12' -> number. Non-numeric -> NULL. #}
{% macro to_num(col, scale=2) -%}
    try_to_decimal(regexp_replace(replace({{ col }}::string, ',', ''), '[^0-9.\\-]', ''), 18, {{ scale }})
{%- endmacro %}

{# UUID-style ids: strip '#', whitespace and braces, lowercase. '#C2C37A5D-...' -> 'c2c37a5d-...' #}
{% macro clean_id(col) -%}
    nullif(lower(regexp_replace(trim({{ col }}::string), '[#{}\\s]', '')), '')
{%- endmacro %}

{# Free-text category -> lowercase snake: ' Cash On Delivery ' -> 'cash_on_delivery' #}
{% macro clean_category(col) -%}
    nullif(regexp_replace(lower(trim({{ col }}::string)), '[\\s-]+', '_'), '')
{%- endmacro %}

{# City names -> 'Lisbon' style; 'lisboa'/'LISBON ' etc. normalised. #}
{% macro clean_city(col) -%}
    case lower(trim({{ col }}::string))
        when 'lisboa' then 'Lisbon'
        when 'oporto' then 'Porto'
        else initcap(nullif(trim({{ col }}::string), ''))
    end
{%- endmacro %}

{# Keep the latest version of each record (incremental loads append new versions). #}
{% macro dedupe(pk, order_by) -%}
    qualify row_number() over (partition by {{ pk }} order by {{ order_by }}) = 1
{%- endmacro %}
