-- Silver: one row per Legistar matter (order, resolution, ordinance, licence, communication...), newest version.
-- ORDERS 2026-12-21-yb-legistar. Rules:
--   1. Newest version of each MatterId across loads (matters change status after filing).
--   2. Personal data: residents are named in the titles of some matter types (licences, public communications and
--      events, grants of location, citations, remembrances) and in appointment and claim titles. For those the
--      title is removed (null) and title_redacted says why; the matter type stays. MatterName, notes, requester
--      and the free-text fields (MatterText*, MatterEXText*) are not carried.
--   3. Dates are the city's local dates (no time of day).
with m as (
    select *
    from {{ ref('raw_legistar_matters') }}
    qualify row_number() over (partition by matter_id order by matter_last_modified_utc desc, _extracted_at desc) = 1
),
r as (
    select m.*,
           case when matter_type_name in ('License', 'Public Communication', 'Public Event', 'Grant of Location',
                                          'Communication', 'Citation', 'Remembrances')
                     then 'type names residents'
                when regexp_matches(coalesce(matter_title, ''), '(?i)\b(re)?appoint|\bclaims?\b|\babutter')
                     then 'appointment, claim or abutter in title' end as redaction_reason
    from m
)
select
    matter_id,
    nullif(trim(matter_file), '')                         as matter_file,
    matter_type_name                                      as matter_type,
    matter_status_name                                    as matter_status,
    matter_body_id                                        as body_id,
    matter_body_name                                      as body_name,
    try_cast(matter_intro_date as date)                   as intro_date,
    try_cast(matter_agenda_date as date)                  as agenda_date,
    try_cast(matter_passed_date as date)                  as passed_date,
    try_cast(matter_enactment_date as date)               as enactment_date,
    nullif(trim(matter_enactment_number), '')             as enactment_number,
    case when redaction_reason is null then nullif(trim(matter_title), '') end as matter_title,
    redaction_reason is not null                          as title_redacted,
    redaction_reason,
    try_cast(matter_last_modified_utc as timestamp)       as last_modified_utc,
    case when matter_file is null or try_cast(matter_intro_date as date) is null then 'missing'
         else 'ok' end                                    as quality,
    _extracted_at,
    _extracted_run_id
from r
