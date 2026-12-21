-- Natural keys of the Legistar bronze (ORDERS 2026-12-21-yb-legistar): one row per id per load. Warn only (R9).
{{ config(severity='warn') }}
select 'matters' as entity, matter_id as id, _extracted_run_id from {{ ref('raw_legistar_matters') }} group by 2, 3 having count(*) > 1
union all select 'events', event_id, _extracted_run_id from {{ ref('raw_legistar_events') }} group by 2, 3 having count(*) > 1
union all select 'event_items', event_item_id, _extracted_run_id from {{ ref('raw_legistar_event_items') }} group by 2, 3 having count(*) > 1
union all select 'votes', vote_id, _extracted_run_id from {{ ref('raw_legistar_votes') }} group by 2, 3 having count(*) > 1
union all select 'sponsors', matter_sponsor_id, _extracted_run_id from {{ ref('raw_legistar_matter_sponsors') }} group by 2, 3 having count(*) > 1
union all select 'persons', person_id, _extracted_run_id from {{ ref('raw_legistar_persons') }} group by 2, 3 having count(*) > 1
