-- Personal data (ORDERS 2026-12-21-yb-assessor): no owner or deed column reaches silver.
select column_name
from information_schema.columns
where table_schema = 'main_silver'
  and table_name = 'stg_assessor_parcels'
  and (column_name like 'own%' or column_name in ('owner1', 'ls_book', 'ls_page', 'cama_id'))
