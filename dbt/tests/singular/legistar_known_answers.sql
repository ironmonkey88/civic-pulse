-- Known answers (ORDERS 2026-12-21-yb-legistar), checked against the API 2026-12-21:
--   matter 26-0005 (2026 Council rules) was sponsored by Lance L. Davis (person 199);
--   the City Council Organizational Meeting was 2026-01-02 at 10:30 AM.
select 'sponsor of 26-0005' as failed where not exists (
    select 1 from {{ ref('stg_legistar_sponsors') }} s join {{ ref('stg_legistar_matters') }} m using (matter_id)
    where m.matter_file = '26-0005' and s.person_id = 199)
union all
select 'organizational meeting 2026-01-02' where not exists (
    select 1 from {{ ref('stg_legistar_events') }}
    where event_date = date '2026-01-02' and body_name = 'City Council Organizational Meeting' and event_time = '10:30 AM')
