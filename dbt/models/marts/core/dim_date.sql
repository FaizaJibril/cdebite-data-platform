with spine as (
    {{ dbt_utils.date_spine(datepart="day", start_date="'2026-01-01'::date", end_date="'2028-01-01'::date") }}
)

select
    date_day::date                        as date_day,
    year(date_day)                        as year,
    month(date_day)                       as month,
    monthname(date_day)                   as month_name,
    weekofyear(date_day)                  as week_of_year,
    dayofweekiso(date_day)                as day_of_week,      -- 1 = Monday
    dayname(date_day)                     as day_name,
    dayofweekiso(date_day) in (6, 7)      as is_weekend
from spine
