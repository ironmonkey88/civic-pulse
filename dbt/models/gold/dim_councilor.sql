{{ config(materialized='table', schema='gold') }}

-- Gold: one row per sitting city councilor (2026 term), from seed `councilors` (the city council page,
-- 2026-12-21), checked against Legistar persons. ORDERS 2026-12-21-yb-legistar. Joins: person_id to
-- stg_legistar_votes / stg_legistar_sponsors; ward to dim_ward (null for at-large seats).
select
    md5(cast(c.person_id as varchar) || '|' || cast(c.term_start_date as varchar)) as councilor_id,
    c.person_id,
    c.full_name,
    p.full_name                                           as legistar_full_name,
    c.full_name = p.full_name                             as name_matches_legistar,
    c.seat,
    c.ward,
    case when c.seat = 'at_large' then 'At large' else 'Ward ' || c.ward end as seat_label,
    nullif(c.office, '')                                  as office,
    c.term_start_date,
    c.source
from {{ ref('councilors') }} c
left join {{ ref('stg_legistar_persons') }} p on p.person_id = c.person_id
