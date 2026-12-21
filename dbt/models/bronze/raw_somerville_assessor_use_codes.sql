{{ config(materialized='view', schema='bronze') }}

-- Bronze: passthrough view over the assessor's use-code lookup (MassGIS L3 M274UC_LUT), append mode,
-- one load per manual run of dlt/somerville_assessor_pipeline.py (ORDERS 2026-12-21-yb-assessor).
select * from {{ source('bronze_raw', 'raw_somerville_assessor_use_codes_raw') }}
