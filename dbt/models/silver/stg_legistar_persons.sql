-- Silver: one row per Legistar person (councilors, staff, other bodies' members), newest version.
-- ORDERS 2026-12-21-yb-legistar. Contact fields (addresses, phones, emails, websites) are dropped: most persons
-- are not elected, and nothing downstream needs them.
select
    person_id,
    nullif(trim(person_full_name), '')            as full_name,
    nullif(trim(person_first_name), '')           as first_name,
    nullif(trim(person_last_name), '')            as last_name,
    person_active_flag = 1                         as is_active,
    person_used_sponsor_flag = 1                   as has_sponsored,
    try_cast(person_last_modified_utc as timestamp) as last_modified_utc,
    case when nullif(trim(person_full_name), '') is null then 'missing' else 'ok' end as quality,
    _extracted_at,
    _extracted_run_id
from {{ ref('raw_legistar_persons') }}
qualify row_number() over (partition by person_id order by _extracted_at desc, person_last_modified_utc desc) = 1
