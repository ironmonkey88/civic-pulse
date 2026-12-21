-- Silver: one row per Legistar event (a meeting of the Council or a committee), newest version.
-- ORDERS 2026-12-21-yb-legistar. EventDate carries no time; EventTime is text like '6:00 PM', New York local.
select
    event_id,
    event_body_id                                         as body_id,
    event_body_name                                       as body_name,
    try_cast(event_date as date)                          as event_date,
    nullif(trim(event_time), '')                          as event_time,
    try_strptime(strftime(try_cast(event_date as date), '%Y-%m-%d') || ' ' || trim(event_time), '%Y-%m-%d %I:%M %p')
                                                          as event_start_local,
    nullif(trim(event_location), '')                      as location,
    event_agenda_status_name                              as agenda_status,
    event_minutes_status_name                             as minutes_status,
    nullif(event_agenda_file, '')                         as agenda_url,
    nullif(event_minutes_file, '')                        as minutes_url,
    event_video_status                                    as video_status,
    nullif(event_in_site_url, '')                         as insite_url,
    try_cast(event_last_modified_utc as timestamp)        as last_modified_utc,
    case when try_cast(event_date as date) is null then 'missing' else 'ok' end as quality,
    _extracted_at,
    _extracted_run_id
from {{ ref('raw_legistar_events') }}
qualify row_number() over (partition by event_id order by event_last_modified_utc desc, _extracted_at desc) = 1
