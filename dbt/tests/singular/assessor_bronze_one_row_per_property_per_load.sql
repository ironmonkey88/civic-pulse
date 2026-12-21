-- Natural key of the assessor bronze (ORDERS 2026-12-21-yb-assessor): one row per (prop_id, fy, load).
-- Warn only (raw never fails a run): FY2025 publishes 12 condo-master ids twice; silver dedups and flags them.
{{ config(severity='warn', warn_if='>12') }}
select prop_id, fy, _extracted_run_id, count(*) as n
from {{ ref('raw_somerville_assessor_parcels') }}
group by 1, 2, 3
having count(*) > 1
