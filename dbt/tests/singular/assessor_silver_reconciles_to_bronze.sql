-- R15 cross-check (ORDERS 2026-12-21-yb-assessor): silver has exactly the distinct properties of the newest
-- bronze load of each fiscal year, and the same total assessed value once repeated ids are counted once.
with cur as (
    select fy, _extracted_run_id
    from {{ ref('raw_somerville_assessor_parcels') }}
    group by 1, 2
    qualify row_number() over (partition by fy order by max(_extracted_at) desc) = 1
),
b as (
    select p.fy, count(distinct p.prop_id) as props,
           sum(p.total_val) filter (where p.rn = 1) as total_value
    from (select p.*, row_number() over (partition by p.prop_id, p.fy order by p.total_val desc nulls last, p._dlt_id) as rn
          from {{ ref('raw_somerville_assessor_parcels') }} p
          join cur c on c.fy = p.fy and c._extracted_run_id = p._extracted_run_id) p
    group by 1
),
s as (
    select fiscal_year as fy, count(*) as props, sum(total_value) as total_value
    from {{ ref('stg_assessor_parcels') }} group by 1
)
select b.fy, b.props as bronze_props, s.props as silver_props, b.total_value as bronze_total, s.total_value as silver_total
from b full join s on s.fy = b.fy
where b.props is distinct from s.props or b.total_value is distinct from s.total_value
