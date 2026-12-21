"""Build page status — what is loaded (Gordon 2026-12-21: "just like for race analyzer, add a build/admin page so we
can easily see what's loaded. include the KPM").

Writes `/var/www/somerville/admin/build/status.json` for `portal/admin/build/index.html`, and first syncs the static
admin pages (`portal/admin/**`: the build page and the knowledge production map) to `/var/www/somerville/admin/`, so
they stay deployed without a hand copy (ORDERS 2026-12-20-kmap). The DBA dashboard (`/admin/index.html`) is written by
generate_admin_dashboard.py and is never touched here.

Read-only on the warehouse. Run by dashboard-refresh.service (every 15 min) under the shared warehouse lock.
Every number comes from a query; each table entry carries the SQL that produced it.
"""
from __future__ import annotations

import json
import shutil
import sys
from datetime import datetime, timezone
from pathlib import Path

import duckdb

REPO = Path(__file__).resolve().parent.parent
DUCKDB_PATH = REPO / "data" / "somerville.duckdb"
PORTAL_ADMIN = REPO / "portal" / "admin"
DOCROOT_ADMIN = Path("/var/www/somerville/admin")

# bronze table -> knowledge-map source_id (portal/admin/knowledge-map/sources.csv)
SOURCE_OF = {
    "raw_311_requests_raw": "src_311",
    "raw_somerville_crime_raw": "src_crime",
    "raw_somerville_traffic_citations_raw": "src_citations",
    "raw_somerville_permits_raw": "src_permits",
    "raw_somerville_at_a_glance_raw": "src_glance",
    "raw_somerville_happiness_survey_raw": "src_survey",
    "raw_somerville_wards_raw": "src_wards",
    "raw_somerville_assessor_parcels_raw": "src_assessor",
    "raw_somerville_assessor_use_codes_raw": "src_assessor",
    "raw_legistar_bodies_raw": "src_legistar",
    "raw_legistar_persons_raw": "src_legistar",
    "raw_legistar_matters_raw": "src_legistar",
    "raw_legistar_matter_sponsors_raw": "src_legistar",
    "raw_legistar_events_raw": "src_legistar",
    "raw_legistar_event_items_raw": "src_legistar",
    "raw_legistar_votes_raw": "src_legistar",
}


def sync_static() -> list[str]:
    """Copy portal/admin/** (not index.html) into the docroot. Skipped where there is no docroot (a laptop)."""
    if not DOCROOT_ADMIN.parent.is_dir():
        return []
    copied = []
    for src in PORTAL_ADMIN.rglob("*"):
        if not src.is_file() or src.relative_to(PORTAL_ADMIN) == Path("index.html"):
            continue
        dst = DOCROOT_ADMIN / src.relative_to(PORTAL_ADMIN)
        dst.parent.mkdir(parents=True, exist_ok=True)
        tmp = dst.with_suffix(dst.suffix + ".tmp")
        shutil.copyfile(src, tmp)
        tmp.replace(dst)  # atomic: a reader never sees a half-written file
        copied.append(str(src.relative_to(PORTAL_ADMIN)))
    return copied


def iso(ts):
    if ts is None:
        return None
    if isinstance(ts, (int, float)):
        return datetime.fromtimestamp(ts, timezone.utc).isoformat()
    return ts.isoformat() if hasattr(ts, "isoformat") else str(ts)


def tables(con):
    out = []
    names = [r[0] for r in con.execute(
        "SELECT table_name FROM duckdb_tables() WHERE schema_name = 'main_bronze' "
        "AND table_name LIKE 'raw_%' AND table_name NOT LIKE '%dbt_results%' ORDER BY table_name").fetchall()]
    for t in names:
        sql = f'SELECT COUNT(*), MAX(CAST(_dlt_load_id AS DOUBLE)) FROM main_bronze."{t}"'
        row = {"table": f"main_bronze.{t}", "source_id": SOURCE_OF.get(t), "sql": sql}
        try:
            n, last = con.execute(sql).fetchone()
            row.update(rows=int(n), last_loaded=iso(last))
        except duckdb.Error:  # no _dlt_load_id column: count only
            row["sql"] = f'SELECT COUNT(*) FROM main_bronze."{t}"'
            row.update(rows=int(con.execute(row["sql"]).fetchone()[0]), last_loaded=None)
        out.append(row)
    return out


def health(con):
    sql = """
        WITH latest AS (
            SELECT source_endpoint, check_status, hours_since_source_update, checked_at,
                   ROW_NUMBER() OVER (PARTITION BY source_endpoint ORDER BY checked_at DESC) AS rn
            FROM main_admin.fct_source_health_raw)
        SELECT source_endpoint, check_status, hours_since_source_update, checked_at FROM latest WHERE rn = 1
        ORDER BY source_endpoint"""
    try:
        rows = con.execute(sql).fetchall()
    except duckdb.Error:
        return {"sql": sql, "rows": []}
    return {"sql": sql, "rows": [{"endpoint": e, "status": s, "hours_since_update": h, "checked_at": iso(c)}
                                 for e, s, h, c in rows]}


def last_run(con):
    sql = ("SELECT run_started_at, run_status, run_duration_seconds FROM main_admin.fct_pipeline_run_raw "
           "WHERE run_status IN ('success', 'failed', 'partial') ORDER BY run_started_at DESC LIMIT 1")
    try:
        r = con.execute(sql).fetchone()
    except duckdb.Error:
        r = None
    return {"sql": sql, "started_at": iso(r[0]) if r else None, "status": r[1] if r else None,
            "duration_seconds": r[2] if r else None}


def main() -> int:
    copied = sync_static()
    con = duckdb.connect(str(DUCKDB_PATH), read_only=True)
    try:
        status = {
            "generated_at": datetime.now(timezone.utc).isoformat(),
            "warehouse_mb": round(DUCKDB_PATH.stat().st_size / 1024 / 1024, 1),
            "last_run": last_run(con),
            "tables": tables(con),
            "source_health": health(con),
        }
    finally:
        con.close()
    target = DOCROOT_ADMIN / "build" / "status.json" if DOCROOT_ADMIN.parent.is_dir() else REPO / "portal" / "admin" / "build" / "status.local.json"
    target.parent.mkdir(parents=True, exist_ok=True)
    tmp = target.with_suffix(".tmp")
    tmp.write_text(json.dumps(status, indent=1))
    tmp.replace(target)
    print(f"build status: {len(status['tables'])} tables -> {target}; synced {len(copied)} static admin files")
    return 0


if __name__ == "__main__":
    sys.exit(main())
