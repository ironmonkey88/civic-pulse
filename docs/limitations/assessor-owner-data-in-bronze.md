---
id: assessor-owner-data-in-bronze
title: Assessor bronze holds owner names and mailing addresses; silver and everything after it do not
severity: info
affects:
  - main_bronze.raw_somerville_assessor_parcels_raw
  - main_silver.stg_assessor_parcels
since: 2026-12-21
status: active
---

# Assessor bronze holds owner names and mailing addresses; silver and everything after it do not

The assessor's file (Socrata `gw4w-w7cw`, MassGIS L3 layer M274Assess) publishes each property's owner name,
owner mailing address, city, state, ZIP and country, and the Registry of Deeds book and page of the last sale.
Bronze keeps the source as published (R9). `stg_assessor_parcels` drops all of them; the singular test
`assessor_silver_no_owner_columns` fails the build if any reaches silver. Most Somerville parcels are homes,
so these are private people: never in gold, the read-only snapshot, an eval or a page. Site addresses stay
(they name a property, not a person), and the vacancy report shows commercial ground floors only
(ORDERS 2026-12-20-vacancy).
