#!/usr/bin/env python3
"""Print the dbt models to skip because their source has never been loaded (2026-12-21).

Legistar and the assessor parcels need a first load by hand (dlt/somerville_legistar_pipeline.py --first-load,
dlt/somerville_assessor_pipeline.py). Until each one's raw tables exist, dbt can't build its models, and run.sh halts
at step 2 with 311, crime and the rest not refreshed. run.sh passes what this prints to --exclude. Prints nothing
once both are loaded.

Usage: python scripts/unloaded_models.py [path-to-duckdb]
"""
import sys

import duckdb

DB = sys.argv[1] if len(sys.argv) > 1 else "data/somerville.duckdb"
SOURCES = {
    # source: (raw tables that must all exist, dbt selectors to skip when one is missing)
    "legistar": (
        ["raw_legistar_bodies_raw", "raw_legistar_persons_raw", "raw_legistar_matters_raw",
         "raw_legistar_matter_sponsors_raw", "raw_legistar_events_raw", "raw_legistar_event_items_raw",
         "raw_legistar_votes_raw"],
        ["raw_legistar_*", "stg_legistar_*", "dim_councilor"]),
    "assessor": (
        ["raw_somerville_assessor_parcels_raw", "raw_somerville_assessor_use_codes_raw"],
        ["raw_somerville_assessor_*", "stg_assessor_parcels"]),
}

con = duckdb.connect(DB, read_only=True)
have = {r[0] for r in con.execute(
    "select table_name from information_schema.tables where table_schema = 'main_bronze'").fetchall()}
con.close()
skip = [m for tables, models in SOURCES.values() if not set(tables) <= have for m in models]
print(" ".join(skip))
