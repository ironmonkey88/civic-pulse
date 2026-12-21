-- Grain of stg_assessor_parcels (ORDERS 2026-12-21-yb-assessor): one row per (prop_id, fiscal_year).
select prop_id, fiscal_year, count(*) as n
from {{ ref('stg_assessor_parcels') }}
group by 1, 2
having count(*) > 1
