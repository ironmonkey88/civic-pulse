{{ config(materialized='view', schema='bronze') }}

-- Bronze: passthrough view over the assessor parcels mirror (ORDERS 2026-12-21-yb-assessor).
-- Source data is owned by dlt (`main_bronze.raw_somerville_assessor_parcels_raw`), append mode: one load
-- per manual run of dlt/somerville_assessor_pipeline.py (annual source). Every load is kept (R10); silver
-- reads the newest load of each fiscal year. Owner names and mailing addresses are here because the
-- source publishes them; silver drops them (docs/limitations/assessor-owner-data-in-bronze.md).
select * from {{ source('bronze_raw', 'raw_somerville_assessor_parcels_raw') }}
