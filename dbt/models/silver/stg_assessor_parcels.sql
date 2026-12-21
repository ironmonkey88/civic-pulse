{{ config(materialized='table', schema='silver', pre_hook=["INSTALL spatial", "LOAD spatial"]) }}

-- Silver: one row per assessed property (PROP_ID) for the newest load of each fiscal year.
-- ORDERS 2026-12-21-yb-assessor, first source of 2026-12-20-vacancy (step 1: the commercial universe).
-- Rules:
--   1. Current load: the newest `_extracted_run_id` per fiscal year (every load stays in bronze, R10).
--   2. Dedup on PROP_ID: FY2025 repeats 12 condo-master ids (use code 995, value 0). The kept row is
--      flagged quality = 'suspect' so the repeat stays visible.
--   3. Personal data removed: owner name, owner mailing address/city/state/zip/country, deed book and page.
--   4. Point from LOC_ID: MassGIS L3 encodes the parcel centroid as F_<x>_<y> in MA State Plane Mainland
--      feet (EPSG:2249); transformed to WGS84. No point -> quality 'invalid'.
--   5. Ward: point in dim_ward polygon (as fct_permits). Outside every ward -> null ward.
--   6. land_use_class from the first digit of the MA DOR use code (0 mixed use, 1 residential, 2 open space,
--      3 commercial, 4 industrial, 5 personal property, 6 forest, 7 agricultural, 8 recreational, 9 exempt).
--   7. Unknowns as null: stories '0', year_built 0, unparseable sale dates.
with loads as (
    select fy, _extracted_run_id,
           row_number() over (partition by fy order by max(_extracted_at) desc) as load_rank
    from {{ ref('raw_somerville_assessor_parcels') }}
    group by fy, _extracted_run_id
),
cur as (
    select p.*,
           count(*) over (partition by p.prop_id, p.fy) as prop_rows,
           row_number() over (partition by p.prop_id, p.fy order by p.total_val desc nulls last, p._dlt_id) as rn
    from {{ ref('raw_somerville_assessor_parcels') }} p
    join loads l on l.fy = p.fy and l._extracted_run_id = p._extracted_run_id and l.load_rank = 1
),
codes as (  -- the use-code lookup from the same load as the parcels
    select distinct on (u.use_code, u._extracted_run_id) u.use_code, u.use_desc, u._extracted_run_id
    from {{ ref('raw_somerville_assessor_use_codes') }} u
    order by u.use_code, u._extracted_run_id
),
pt as (
    select c.*,
           case when regexp_matches(c.loc_id, '^F_[0-9]+_[0-9]+$')
                then st_transform(st_point(cast(split_part(c.loc_id, '_', 2) as double),
                                           cast(split_part(c.loc_id, '_', 3) as double)),
                                  'EPSG:2249', 'EPSG:4326', always_xy := true) end as geom
    from cur c
    where c.rn = 1
),
ward_polys as (
    select ward, st_geomfromtext(geometry_wkt_wgs84) as wgeom from {{ ref('dim_ward') }}
)
select
    p.prop_id,
    cast(p.fy as integer)                                               as fiscal_year,
    p.loc_id,
    round(st_y(p.geom), 6)                                              as latitude,
    round(st_x(p.geom), 6)                                              as longitude,
    w.ward,
    nullif(trim(regexp_replace(p.site_addr, '\s+', ' ', 'g')), '')      as site_address,
    nullif(trim(p.addr_num), '')                                        as address_number,
    nullif(trim(p.full_str), '')                                        as street,
    nullif(trim(p.location), '')                                        as unit,
    p.use_code,
    cd.use_desc                                                         as use_description,
    case left(p.use_code, 1)
        when '0' then 'mixed_use' when '1' then 'residential' when '2' then 'open_space'
        when '3' then 'commercial' when '4' then 'industrial' when '5' then 'personal_property'
        when '6' then 'forest' when '7' then 'agricultural' when '8' then 'recreational'
        when '9' then 'exempt' end                                      as land_use_class,
    nullif(trim(p.zoning), '')                                          as zoning,
    p.bld_area                                                          as building_area_sqft,
    p.res_area                                                          as residential_area_sqft,
    p.units                                                             as units,
    nullif(try_cast(p.stories as double), 0)                            as stories,
    nullif(p.year_built, 0)                                             as year_built,
    nullif(trim(p.style), '')                                           as building_style,
    p.lot_size                                                          as lot_size_acres,
    p.bldg_val                                                          as building_value,
    p.land_val                                                          as land_value,
    p.other_val                                                         as other_value,
    p.total_val                                                         as total_value,
    try_strptime(p.ls_date, '%Y%m%d')::date                             as last_sale_date,
    nullif(p.ls_price, 0)                                               as last_sale_price,
    case when p.geom is null then 'invalid'
         when p.use_code is null or p.site_addr is null then 'missing'
         when p.prop_rows > 1 then 'suspect'
         else 'ok' end                                                  as quality,
    p._extracted_at,
    p._extracted_run_id,
    p._source_endpoint
from pt p
left join codes cd on cd.use_code = p.use_code and cd._extracted_run_id = p._extracted_run_id
left join ward_polys w on p.geom is not null and st_contains(w.wgeom, p.geom)
