-- Grain of stg_legistar_votes (ORDERS 2026-12-21-yb-legistar): one vote per (event item, person).
select event_item_id, person_id, count(*) n from {{ ref('stg_legistar_votes') }} group by 1, 2 having count(*) > 1
