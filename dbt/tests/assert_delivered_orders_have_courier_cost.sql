-- Warn if more than 5% of delivered orders could not be matched to a courier shift
-- (their margin would be overstated because courier cost is missing).
{{ config(severity='warn') }}
select count_if(courier_cost is null) as unmatched, count(*) as delivered
from {{ ref('fct_orders') }}
where is_delivered
having count_if(courier_cost is null) > 0.05 * count(*)
