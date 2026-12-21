{{ config(materialized='view', schema='bronze') }}

-- Bronze: passthrough view over main_bronze.raw_legistar_matter_sponsors_raw (dlt, append: every load kept, R10).
-- ORDERS 2026-12-21-yb-legistar. Source: Legistar Web API, see dlt/somerville_legistar_pipeline.py.
select * from {{ source('bronze_raw', 'raw_legistar_matter_sponsors_raw') }}
