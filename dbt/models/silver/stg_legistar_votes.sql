-- Silver: one row per vote (event item x person), from the newest load that read that item's votes, with the
-- meeting and matter it belongs to. ORDERS 2026-12-21-yb-legistar. Votes are read only for items with a pass/fail
-- flag (the pipeline's rule); the item title is not carried (it repeats the matter title, see stg_legistar_matters).
with latest as (
    select vote_event_item_id as event_item_id, max(_extracted_at) as at
    from {{ ref('raw_legistar_votes') }} group by 1
),
items as (
    select event_item_id, event_item_event_id, event_item_matter_id, event_item_action_name, event_item_passed_flag_name
    from {{ ref('raw_legistar_event_items') }}
    qualify row_number() over (partition by event_item_id order by event_item_last_modified_utc desc, _extracted_at desc) = 1
)
select
    v.vote_id,
    v.vote_event_item_id                                  as event_item_id,
    i.event_item_event_id                                 as event_id,
    i.event_item_matter_id                                as matter_id,
    v.vote_person_id                                      as person_id,
    nullif(trim(v.vote_person_name), '')                  as person_name,
    v.vote_value_name                                     as vote_value,
    i.event_item_action_name                              as action,
    i.event_item_passed_flag_name                         as item_result,
    try_cast(v.vote_last_modified_utc as timestamp)       as last_modified_utc,
    case when i.event_item_id is null then 'invalid'
         when v.vote_value_name is null or v.vote_person_id is null then 'missing' else 'ok' end as quality,
    v._extracted_at,
    v._extracted_run_id
from {{ ref('raw_legistar_votes') }} v
join latest l on l.event_item_id = v.vote_event_item_id and l.at = v._extracted_at
left join items i on i.event_item_id = v.vote_event_item_id
qualify row_number() over (partition by v.vote_event_item_id, v.vote_person_id order by v.vote_last_modified_utc desc, v.vote_id desc) = 1
