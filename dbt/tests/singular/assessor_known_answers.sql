-- Known answers for the assessor source (ORDERS 2026-12-21-yb-assessor), from the 2026-12-20-vacancy test cases:
--   10 Prospect St: about 196,500 sq ft of lab and office space (order) -> building_area_sqft 196,495, use 3420.
--   406 Washington St (The Biscuit, closed end of 2019): a restaurant parcel -> use code 3260, Ward 2.
-- Returns a row for each answer that no longer holds.
with s as (select * from {{ ref('stg_assessor_parcels') }} where fiscal_year = 2025)
select '10 Prospect St' as test_case from s
where site_address = '10 PROSPECT ST' and not (building_area_sqft between 196000 and 197000 and use_code = '3420')
union all
select '10 Prospect St missing' where not exists (select 1 from s where site_address = '10 PROSPECT ST')
union all
select '406 Washington St' from s
where site_address = '406 WASHINGTON ST' and not (use_code = '3260' and ward = '2')
union all
select '406 Washington St missing' where not exists (select 1 from s where site_address = '406 WASHINGTON ST')
