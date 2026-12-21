-- Silver: one row per sponsor of a matter (matter x sponsor), from the newest load that read that matter's
-- sponsors (a sponsor removed later disappears with the next read). ORDERS 2026-12-21-yb-legistar.
with latest as (
    select matter_sponsor_matter_id as matter_id, max(_extracted_at) as at
    from {{ ref('raw_legistar_matter_sponsors') }} group by 1
)
select
    s.matter_sponsor_id                                   as sponsor_id,
    s.matter_sponsor_matter_id                            as matter_id,
    s.matter_sponsor_name_id                              as person_id,
    nullif(trim(s.matter_sponsor_name), '')               as sponsor_name,
    s.matter_sponsor_sequence                             as sponsor_sequence,
    s.matter_sponsor_sequence = 0                         as is_lead_sponsor,
    case when s.matter_sponsor_name_id is null then 'missing' else 'ok' end as quality,
    s._extracted_at,
    s._extracted_run_id
from {{ ref('raw_legistar_matter_sponsors') }} s
join latest l on l.matter_id = s.matter_sponsor_matter_id and l.at = s._extracted_at
qualify row_number() over (partition by s.matter_sponsor_id order by s.matter_sponsor_last_modified_utc desc) = 1
