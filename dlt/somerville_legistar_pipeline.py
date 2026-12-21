"""Somerville City Council record from the public Legistar Web API into bronze (ORDERS 2026-12-21-yb-legistar).

Source: https://webapi.legistar.com/v1/somervillema (Granicus Legistar; public, no auth). Checked from the box
2026-12-21: answers 200. The cloud's 403 was the CDN. Top-level /eventitems, /votes and /mattersponsors are refused
("Access Denied"), so children are read through their parents: /matters/{id}/sponsors, /events/{id}/eventitems,
/eventitems/{id}/votes. List pages return at most 1,000 rows ($top/$skip).

Entities -> main_bronze tables (append; every load kept, R10; silver keeps the newest version of each id):
  bodies          raw_legistar_bodies_raw          full list each run (32 rows)
  persons         raw_legistar_persons_raw         full list each run (all persons; contact fields dropped in silver)
  matters         raw_legistar_matters_raw         incremental on MatterLastModifiedUtc
  matter_sponsors raw_legistar_matter_sponsors_raw for every matter pulled this run
  events          raw_legistar_events_raw          incremental on EventLastModifiedUtc
  event_items     raw_legistar_event_items_raw     for changed events AND every event in the trailing window
  votes           raw_legistar_votes_raw           for those events' items that carry a pass/fail flag
Why the trailing window: an event's EventLastModifiedUtc does not move when its votes are entered (event 4114,
2026-12-17, last modified 2026-11-14; its votes were entered 2026-12-21), so items and votes of every event from
WINDOW_DAYS back to 14 days ahead are re-read each run.

First run (empty bronze): matters and events since LEGISTAR_SINCE (default 2020-01-01; matters go back to 2009-11-12).
Originals: every API page as-is to data/raw/legistar/<date>/<run_id>/ and
s3://wongway-knowledge/civic-pulse/raw/legistar/<date>/<run_id>/ (write once, yb-council rule), before parsing.
Times: *LastModifiedUtc are UTC; EventDate + EventTime are New York local, as the city gives them.

Usage: python dlt/somerville_legistar_pipeline.py [RUN_ID] [--no-s3] [--first-load]
  --first-load is required when bronze has no Legistar data (the daily run never starts the multi-hour first load)
  env: DUCKDB_PATH (test database), LEGISTAR_SINCE (first-load start date), LEGISTAR_WINDOW_DAYS (default 60)
"""
import json
import os
import sys
import time
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

import dlt
import duckdb
import requests
from ulid import ULID

BASE = "https://webapi.legistar.com/v1/somervillema"
DUCKDB_PATH = os.environ.get("DUCKDB_PATH", "/home/ubuntu/civic-pulse/data/somerville.duckdb")
SINCE = os.environ.get("LEGISTAR_SINCE", "2020-01-01")
WINDOW_DAYS = int(os.environ.get("LEGISTAR_WINDOW_DAYS", "60"))
REPO_ROOT = Path(__file__).resolve().parent.parent
S3_PREFIX = "s3://wongway-knowledge/civic-pulse/raw/legistar"
PAUSE = 0.15  # seconds between requests: be polite to the city's API
SESSION = requests.Session()
SESSION.headers["User-Agent"] = "civic-data-client/1.0"


class Originals:
    """Keeps every API page as-is, locally and (unless --no-s3) in S3, under a run-unique folder."""

    def __init__(self, run_id: str, day: str, s3: bool):
        self.dir = REPO_ROOT / "data" / "raw" / "legistar" / day / run_id
        self.s3 = None
        self.s3_dir = f"{S3_PREFIX}/{day}/{run_id}"
        if s3:
            import s3fs
            self.s3 = s3fs.S3FileSystem()
        self.n = 0

    def keep(self, name: str, body: bytes) -> None:
        path = self.dir / f"{name}.json"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(body)
        if self.s3 is not None:
            key = f"{self.s3_dir}/{name}.json"
            if not self.s3.exists(key):
                self.s3.put(str(path), key)
        self.n += 1


def get(path: str, params: dict, originals: Originals, name: str) -> list | dict:
    for attempt in range(5):
        time.sleep(PAUSE)
        r = SESSION.get(f"{BASE}/{path}", params=params, timeout=90)
        if r.status_code in (403, 429) or r.status_code >= 500:
            wait = 10 * (attempt + 1)
            print(f"  {path}: HTTP {r.status_code}, retry in {wait}s", flush=True)
            time.sleep(wait)
            continue
        r.raise_for_status()
        originals.keep(name, r.content)
        return r.json()
    raise SystemExit(f"{path}: refused 5 times (last HTTP {r.status_code}); stopping, nothing loaded")


def pages(path: str, params: dict, originals: Originals, name: str, order: str) -> list[dict]:
    out, skip = [], 0
    while True:
        batch = get(path, {**params, "$top": 1000, "$skip": skip, "$orderby": order}, originals, f"{name}/skip{skip:06d}")
        out.extend(batch)
        if len(batch) < 1000:
            return out
        skip += 1000


def high_water(con, table: str, col: str) -> str | None:
    try:
        v = con.execute(f'select max("{col}") from main_bronze.{table}').fetchone()[0]
    except duckdb.CatalogException:
        return None
    return v


def main() -> None:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    run_id = args[0] if args else str(ULID())
    now = datetime.now(timezone.utc).replace(tzinfo=None)
    day = now.strftime("%Y-%m-%d")
    originals = Originals(run_id, day, s3="--no-s3" not in sys.argv)
    print(f"\n=== somerville_legistar pipeline run {run_id} ===\n  destination: duckdb @ {DUCKDB_PATH}")

    try:
        con = duckdb.connect(DUCKDB_PATH, read_only=True)
        hw_m = high_water(con, "raw_legistar_matters_raw", "matter_last_modified_utc")
        hw_e = high_water(con, "raw_legistar_events_raw", "event_last_modified_utc")
        con.close()
    except duckdb.IOException:
        hw_m = hw_e = None

    if (hw_m is None or hw_e is None) and "--first-load" not in sys.argv:
        # The first load (since LEGISTAR_SINCE) is hours of requests: never start it inside the daily run.
        print("  no Legistar data in bronze yet: run this once by hand with --first-load (see ORDERS yb-legistar)")
        sys.exit(3)

    def since_filter(field: str, hw, first_field: str) -> str:
        if hw:  # one hour of overlap; silver keeps the newest version of each id
            t = (datetime.fromisoformat(str(hw)) - timedelta(hours=1)).strftime("%Y-%m-%dT%H:%M:%S")
            return f"{field} gt datetime'{t}'"
        return f"{first_field} ge datetime'{SINCE}'"

    bodies = get("bodies", {}, originals, "bodies")
    persons = get("persons", {}, originals, "persons")
    matters = pages("matters", {"$filter": since_filter("MatterLastModifiedUtc", hw_m, "MatterIntroDate")},
                    originals, "matters", "MatterId")
    events = pages("events", {"$filter": since_filter("EventLastModifiedUtc", hw_e, "EventDate")},
                   originals, "events", "EventId")
    lo = (date.today() - timedelta(days=WINDOW_DAYS)).isoformat()
    hi = (date.today() + timedelta(days=14)).isoformat()
    window = pages("events", {"$filter": f"EventDate ge datetime'{lo}' and EventDate le datetime'{hi}'"},
                   originals, "events_window", "EventId")
    print(f"  bodies {len(bodies)}, persons {len(persons)}, matters {len(matters)}, events {len(events)}"
          f" (+{len(window)} in the {lo}..{hi} window)", flush=True)

    sponsors = []
    for i, m in enumerate(matters):
        sponsors.extend(get(f"matters/{m['MatterId']}/sponsors", {}, originals, f"sponsors/{m['MatterId']}"))
        if i and i % 500 == 0:
            print(f"    sponsors: {i}/{len(matters)} matters", flush=True)
    event_ids = sorted({e["EventId"] for e in events} | {e["EventId"] for e in window})
    items, votes = [], []
    for i, eid in enumerate(event_ids):
        ei = get(f"events/{eid}/eventitems", {"AgendaNote": 1, "MinutesNote": 1}, originals, f"event_items/{eid}")
        items.extend(ei)
        for it in ei:
            if it.get("EventItemPassedFlag") is not None:
                votes.extend(get(f"eventitems/{it['EventItemId']}/votes", {}, originals, f"votes/{it['EventItemId']}"))
        if i and i % 100 == 0:
            print(f"    event items: {i}/{len(event_ids)} events, {len(votes)} votes so far", flush=True)
    print(f"  sponsors {len(sponsors)}, event items {len(items)}, votes {len(votes)}; {originals.n} pages kept", flush=True)

    data = {"bodies": bodies, "persons": persons, "matters": matters, "matter_sponsors": sponsors,
            "events": events + [e for e in window if e["EventId"] not in {x["EventId"] for x in events}],
            "event_items": items, "votes": votes}

    def resource(entity: str, rows: list[dict]):
        @dlt.resource(name=f"raw_legistar_{entity}_raw", write_disposition="append", max_table_nesting=0)
        def _r():
            for row in rows:
                row = {k: (json.dumps(v) if isinstance(v, (list, dict)) else v) for k, v in row.items()}
                row["_extracted_at"] = now
                row["_extracted_run_id"] = run_id
                row["_source_endpoint"] = f"{BASE}/{entity}"
                yield row
        return _r

    pipeline = dlt.pipeline(pipeline_name="somerville_legistar",
                            destination=dlt.destinations.duckdb(DUCKDB_PATH), dataset_name="main_bronze")
    info = pipeline.run([resource(k, v)() for k, v in data.items() if v])
    print(f"\nload info: {info}")
    con = duckdb.connect(DUCKDB_PATH, read_only=True)
    for k, v in data.items():
        if not v:
            print(f"  raw_legistar_{k}_raw: nothing new this run")
            continue
        n = con.execute(f"select count(*) from main_bronze.raw_legistar_{k}_raw where _extracted_run_id = ?",
                        [run_id]).fetchone()[0]
        if n != len(v):
            raise SystemExit(f"raw_legistar_{k}_raw: {n} rows landed, {len(v)} read")
        print(f"  raw_legistar_{k}_raw: {n:,} rows landed (matches what the API returned)")


if __name__ == "__main__":
    main()
