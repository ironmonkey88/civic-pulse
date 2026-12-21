-- Personal data (ORDERS 2026-12-21-yb-legistar): no title survives for a matter type that names residents.
select matter_id, matter_type from {{ ref('stg_legistar_matters') }}
where matter_title is not null
  and (matter_type in ('License', 'Public Communication', 'Public Event', 'Grant of Location', 'Communication', 'Citation', 'Remembrances')
       or regexp_matches(matter_title, '(?i)\b(re)?appoint|\bclaims?\b|\babutter'))
