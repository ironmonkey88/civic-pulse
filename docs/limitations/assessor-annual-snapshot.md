---
id: assessor-annual-snapshot
title: Assessor data is one fiscal year's snapshot, loaded by hand; use codes describe the property, not the tenant
severity: warning
affects:
  - main_silver.stg_assessor_parcels
since: 2026-12-21
status: active
---

# Assessor data is one fiscal year's snapshot, loaded by hand; use codes describe the property, not the tenant

- **Cadence.** The city publishes one file per fiscal year (FY2025, updated 2025-04-23). The pipeline is run
  by hand when a new year appears; bronze freshness warns after 400 days and errors after 760. Each load is
  kept; silver shows the newest load of each fiscal year.
- **Use codes are the assessor's class, not who is in the building.** A 3260 (eating and drinking) parcel stays
  3260 after the restaurant closes: The Biscuit (406 Washington St, closed end of 2019) is still 3260 in FY2025.
  That is why the vacancy report needs signs of life (licences, permits, listings) on top.
- **Codes mix two vocabularies.** Four-character codes follow the MA DOR classes (first digit: 0 mixed use,
  1 residential, 3 commercial, 4 industrial, 9 exempt). Some descriptions are the assessor's CAMA model labels
  ("STORE/SHOP MDL-94"), and some 0xxx codes are shops with flats above. `land_use_class` uses the first digit only.
- **Condos.** Each condo unit is its own property; units share one `loc_id`. 518 parcel points hold the 592
  commercial properties. Twelve condo-master ids (use 995, value 0) appear twice; silver keeps one, quality suspect.
- **No storey of use.** The file says how many storeys a building has (`stories`, null where the source has 0),
  not which floor each use is on, so "ground floor" has to come from use code and building type (vacancy order).
- **Location.** The point is the parcel centroid from `loc_id`, not the shop front; 3 properties have no usable
  `loc_id` (quality invalid, no ward). Every other point falls in a ward.
- **Parcel shapes not loaded.** DuckDB spatial can't read the polygons' curved geometry; nothing needs them yet.
