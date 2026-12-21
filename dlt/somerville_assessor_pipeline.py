"""Somerville assessor parcels (Socrata `gw4w-w7cw`, FY2025 Tax Parcels) into bronze.

ORDERS 2026-12-21-yb-assessor (first source of 2026-12-20-vacancy). The city publishes its assessor's
data once a year as a MassGIS Level 3 parcel file geodatabase (M274 = Somerville): a zip holding
`M274_parcels_CY25_FY25_sde.gdb`. Two tables in it are loaded as they are:
  - M274Assess  -> main_bronze.raw_somerville_assessor_parcels_raw    (one row per assessed property;
                   19,013 rows in FY2025; PROP_ID repeats for 12 condo-master rows, use code 995, value 0)
  - M274UC_LUT  -> main_bronze.raw_somerville_assessor_use_codes_raw  (use code -> description, 658 rows)
The parcel polygons (M274TaxPar) are not loaded: DuckDB spatial can't read their curved geometry
("Unsupported geometry type in WKB"), and none is needed: LOC_ID carries the parcel's centroid in MA State
Plane feet (F_<x>_<y>), which silver turns into a point.

Bronze keeps the source shape, owner names and mailing addresses included (public record as published);
silver drops them (docs/limitations/assessor-owner-data-in-bronze.md).

Cadence: annual (a new fiscal year's file, usually in spring). Not wired into run.sh: run it by hand when
the city publishes a new FY. Every run downloads the zip, keeps it as-is under
s3://wongway-knowledge/civic-pulse/raw/assessor/<date>/ (write once, never overwrite: yb-council rule) and
in data/raw/assessor/<date>/, then appends one load (R10: each load kept; silver reads the newest load of
each fiscal year). Row counts are checked against the geodatabase's own count before loading.

Audit columns per row: _extracted_at, _extracted_run_id, _source_endpoint, _source_file, _source_layer.

Usage:
    python dlt/somerville_assessor_pipeline.py [RUN_ID] [--no-s3]
    (--no-s3 only for a test run against a scratch database; DUCKDB_PATH overrides the database.)
"""
import os
import sys
import zipfile
from datetime import datetime, timezone
from pathlib import Path

import dlt
import duckdb
import requests
from ulid import ULID

DATASET_ID = "gw4w-w7cw"
DOWNLOAD_URL = f"https://data.somervillema.gov/download/{DATASET_ID}/application%2Fzip"
SOURCE_ENDPOINT = f"https://data.somervillema.gov/d/{DATASET_ID}"
REPO_ROOT = Path(__file__).resolve().parent.parent
DUCKDB_PATH = os.environ.get("DUCKDB_PATH", "/home/ubuntu/civic-pulse/data/somerville.duckdb")
S3_PREFIX = "s3://wongway-knowledge/civic-pulse/raw/assessor"
LAYERS = {
    "M274Assess": "raw_somerville_assessor_parcels_raw",
    "M274UC_LUT": "raw_somerville_assessor_use_codes_raw",
}


def download(day: str) -> Path:
    raw_dir = REPO_ROOT / "data" / "raw" / "assessor" / day
    raw_dir.mkdir(parents=True, exist_ok=True)
    resp = requests.get(DOWNLOAD_URL, timeout=300)
    resp.raise_for_status()
    cd = resp.headers.get("content-disposition", "")
    name = cd.split("filename=")[-1].strip('"; ') if "filename=" in cd else "M274_parcels_gdb.zip"
    path = raw_dir / name
    path.write_bytes(resp.content)
    print(f"  downloaded {len(resp.content):,} bytes -> {path}")
    return path


def keep_original(path: Path, day: str) -> None:
    """Write the zip to S3 once; a file already there for that day is never overwritten."""
    import s3fs

    fs = s3fs.S3FileSystem()
    key = f"{S3_PREFIX}/{day}/{path.name}"
    if fs.exists(key):
        print(f"  original already in S3: {key} (not overwritten)")
        return
    fs.put(str(path), key)
    print(f"  original -> {key}")


def read_layers(zip_path: Path) -> dict[str, list[dict]]:
    out_dir = zip_path.parent / "unzipped"
    with zipfile.ZipFile(zip_path) as z:
        z.extractall(out_dir)
    gdbs = sorted(out_dir.glob("*.gdb"))
    if len(gdbs) != 1:
        raise SystemExit(f"expected one .gdb in {zip_path.name}, found {[g.name for g in gdbs]}")
    gdb = gdbs[0]
    con = duckdb.connect()
    con.execute("INSTALL spatial")
    con.execute("LOAD spatial")
    tables = {}
    for layer in LAYERS:
        rel = con.sql(f"select * from st_read('{gdb}', layer='{layer}')")
        rows = [dict(zip(rel.columns, r)) for r in rel.fetchall()]
        expected = con.sql(f"select count(*) from st_read('{gdb}', layer='{layer}')").fetchone()[0]
        if len(rows) != expected or not rows:
            raise SystemExit(f"{layer}: read {len(rows)} rows, source count {expected}")
        for r in rows:
            r["_source_file"] = f"{zip_path.name}:{gdb.name}"
            r["_source_layer"] = layer
        tables[layer] = rows
        print(f"  {layer}: {len(rows):,} rows (source count {expected:,})")
    return tables


def main() -> None:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    run_id = args[0] if args else str(ULID())
    extracted_at = datetime.now(timezone.utc).replace(tzinfo=None)
    day = extracted_at.strftime("%Y-%m-%d")
    print(f"\n=== somerville_assessor pipeline run {run_id} ===")
    print(f"  destination: duckdb @ {DUCKDB_PATH}")
    zip_path = download(day)
    if "--no-s3" in sys.argv:
        print("  --no-s3: original kept locally only (test run)")
    else:
        keep_original(zip_path, day)
    tables = read_layers(zip_path)

    def resource(layer: str, table: str):
        @dlt.resource(name=table, write_disposition="append")
        def _r():
            for row in tables[layer]:
                row["_extracted_at"] = extracted_at
                row["_extracted_run_id"] = run_id
                row["_source_endpoint"] = SOURCE_ENDPOINT
                yield row
        return _r

    pipeline = dlt.pipeline(
        pipeline_name="somerville_assessor",
        destination=dlt.destinations.duckdb(DUCKDB_PATH),
        dataset_name="main_bronze",
    )
    info = pipeline.run([resource(layer, table)() for layer, table in LAYERS.items()])
    print(f"\nload info: {info}")
    con = duckdb.connect(DUCKDB_PATH, read_only=True)
    for layer, table in LAYERS.items():
        n = con.execute(f"select count(*) from main_bronze.{table} where _extracted_run_id = ?", [run_id]).fetchone()[0]
        if n != len(tables[layer]):
            raise SystemExit(f"{table}: {n} rows landed for run {run_id}, read {len(tables[layer])}")
        print(f"  {table}: {n:,} rows landed (matches source)")


if __name__ == "__main__":
    main()
