#!/usr/bin/env bash
# run.sh — single entry point for the Somerville 311 pipeline.
# See ARCHITECTURE.md for run order rationale.
#
# Run types (first positional arg, default 'manual'):
#   daily    — invoked by systemd pipeline-refresh.service
#   manual   — invoked by a human
#   backfill — special historical reload
#
# Order:
#   0. record run start  — main_admin.fct_pipeline_run_raw, returns run_id
#   1. dlt ingest 311    — Somerville 311 SODA API → raw_311_requests_raw (merge on `id`)
#   1b. dlt ingest crime — Somerville crime SODA API → raw_somerville_crime_raw (merge on `incnum`)
#   1c. dlt ingest citations — SPD traffic citations SODA API → raw_somerville_traffic_citations_raw (merge on `citationnum`)
#   1d. dbt snapshot     — snap_311_status: 311 status history (CP-12), captured, does not halt
#   2. dbt run bronze gold
#   3. dbt test bronze gold (capture exit; do NOT halt)
#   4. dlt load_dbt_results — append run_results.json into raw_dbt_results_raw
#   5. dbt run admin     — fct_data_profile, dim_data_quality_test, fct_test_run
#   5b. dbt test admin   — drift-fail guardrail (capture exit; do NOT halt)
#   6. dbt docs generate — keep /docs current
#   7. /metrics page     — regenerate from semantics/views/*.view.yml
#   8. /trust page       — regenerate from main_admin.fct_test_run
#   9. limitations index — regenerate docs/limitations/_index.yaml from .md frontmatter
#  10. record run end    — UPDATE fct_pipeline_run_raw with status + stage outcomes
#
# Exit code (Plan 53, Gordon 2026-10-23): 0 on success AND on partial (failing
# tests, data loaded), so pipeline-refresh's OnSuccess= jobs still run. Only a
# halted stage exits non-zero. The run is still recorded as `partial` in
# fct_pipeline_run_raw, and data/run_status.txt carries the status plus the
# failing tests for scripts/hc_ping.sh, which alerts on anything but success.

set -euo pipefail

REPO_ROOT="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
cd "$REPO_ROOT"

# dlt keeps every completed load package under ~/.dlt/pipelines/*/load/loaded
# unless told otherwise (~38 MB/day for somerville_311; 4.7 GB by 2026-10-12).
# Delete each package's completed job files after a successful load. Packages
# with failed jobs are kept for debugging (dlt skips them).
export LOAD__DELETE_COMPLETED_JOBS=true

# Activate venv (dbt, dlt, duckdb live here)
# shellcheck disable=SC1091
source "$REPO_ROOT/.venv/bin/activate"

# Portal deploy helper — Plan 14b (2026-05-13); tightened Plan 29
# (2026-05-21). The portal docroot /var/www/somerville should be
# ubuntu-owned; if a stray `sudo cp` elsewhere has flipped a target
# file to root, this self-heals before the cp. Sudoers allows ubuntu
# to chown files under /var/www/somerville without a password
# (configured Plan 14b).
#
# Plan 29 changes:
#   1. Source-file precondition: refuse to deploy a file the generator
#      didn't produce. Previously a generator that exited 0 without
#      writing the file would leave the previous portal page in place
#      and the run would report success — a silent stale-trust-surface
#      failure mode.
#   2. `chown` no longer masked with `|| true`. If passwordless sudo is
#      mis-configured, the ERR trap surfaces the failure instead of
#      letting it slide. Sudoers regression should be visible, not
#      buried.
#   3. Atomic write: cp to ${dst}.tmp then mv into place, so an
#      interrupted-mid-cp window cannot leave a half-written portal
#      file under nginx.
deploy_html() {
    local src="$1"
    local dst="$2"
    if [ ! -f "$src" ]; then
        echo "ERROR: source file $src was not generated; refusing to deploy" >&2
        return 1
    fi
    if [ -e "$dst" ] && [ ! -w "$dst" ]; then
        sudo chown ubuntu:ubuntu "$dst"
    fi
    cp "$src" "${dst}.tmp"
    mv "${dst}.tmp" "$dst"
}

RUN_TYPE="${1:-manual}"

# Step 0: record run start, capture run_id
RUN_ID=$(python scripts/pipeline_run_start.py --run-type="$RUN_TYPE")
echo "==> 0/10 pipeline run started: $RUN_ID ($RUN_TYPE)"

# Stage state — bash variables, updated as we go, written into run record on exit
BRONZE_STATUS="not_run"
GOLD_STATUS="not_run"
ADMIN_STATUS="not_run"
DBT_TEST_EXIT=0
DBT_ADMIN_TEST_EXIT=0
ERROR_STAGE="setup"
RUN_STATUS_FILE="$REPO_ROOT/data/run_status.txt"
FAILED_TESTS=""
# Overwritten at the end; if the run dies first, "running" makes hc_ping alert.
printf 'running\nrun %s\n' "$RUN_ID" > "$RUN_STATUS_FILE"

# Trap: any unhandled non-zero exit records the failure and bubbles up.
on_error() {
    local code=$?
    set +e
    python scripts/pipeline_run_end.py \
        --run-id="$RUN_ID" \
        --status=failed \
        --error-stage="$ERROR_STAGE" \
        --error-message="run.sh halted at stage $ERROR_STAGE with exit $code" \
        --bronze-status="$BRONZE_STATUS" \
        --gold-status="$GOLD_STATUS" \
        --admin-status="$ADMIN_STATUS"
    printf 'failed\nrun %s halted at stage %s with exit %s\n' "$RUN_ID" "$ERROR_STAGE" "$code" > "$RUN_STATUS_FILE"
    exit $code
}
trap on_error ERR

# Step 1: dlt ingest 311 (full pull + merge on `id`)
ERROR_STAGE="dlt_ingest_311"
echo "==> 1/10 dlt ingest somerville 311"
python dlt/somerville_311_pipeline.py "$RUN_ID"

# Step 1b: dlt ingest crime (full pull + merge on `incnum`)
# 22K rows / ~8 sec. Source updates daily with 1-month delay, so daily
# refresh on the 311 cadence fits. Added Plan 12 Phase 3 (2026-05-13).
ERROR_STAGE="dlt_ingest_crime"
echo "==> 1b/10 dlt ingest somerville crime"
python dlt/somerville_crime_pipeline.py "$RUN_ID"

# Step 1c: dlt ingest traffic citations (full pull + merge on `citationnum`)
# 67K rows. Source updates daily with 1-month delay, same cadence as
# crime. Added Prompt 11 Phase C (2026-05-14).
ERROR_STAGE="dlt_ingest_traffic_citations"
echo "==> 1c/10 dlt ingest somerville traffic citations"
python dlt/somerville_traffic_citations_pipeline.py "$RUN_ID"

# Step 1c2: dlt ingest Legistar (City Council matters, sponsors, events, items, votes; ORDERS 2026-12-21-yb-legistar).
# Incremental on last-modified, plus a 60-day re-read of recent meetings' items and votes (~5 min a day).
# Captured, not halting: a refusal by the city's CDN must not stop 311 and the rest; the run reports it.
ERROR_STAGE="dlt_ingest_legistar"
echo "==> 1c2/10 dlt ingest legistar (captured)"
LEGISTAR_EXIT=0
python dlt/somerville_legistar_pipeline.py "$RUN_ID" || LEGISTAR_EXIT=$?
if [ "$LEGISTAR_EXIT" -ne 0 ]; then
    FAILED_TESTS+="dlt ingest legistar failed (exit $LEGISTAR_EXIT): council data not refreshed today"$'\n'
fi

# Step 1c3: dbt seed (hand-kept reference data: councilors). Cheap; keeps a seed edit live the same day.
ERROR_STAGE="dbt_seed"
echo "==> 1c3/10 dbt seed"
( cd dbt && dbt seed )

# Step 1d: dbt snapshot — CP-12 311 status history (SCD2). The city publishes only the
# current status and step 1 merges on id, so this is the only place history is kept.
# Captured, not halting: a missed day loses that day's changes, it doesn't break the run.
ERROR_STAGE="dbt_snapshot"
echo "==> 1d/10 dbt snapshot (311 status history)"
SNAP_EXIT=0
( cd dbt && dbt snapshot --select snap_311_status ) || SNAP_EXIT=$?
if [ "$SNAP_EXIT" -ne 0 ]; then
    FAILED_TESTS+="dbt snapshot snap_311_status failed (exit $SNAP_EXIT): today's status changes not kept"$'\n'
fi

# Step 2: dbt run bronze + silver + gold. Models whose source was never loaded (Legistar, assessor: first load is by
# hand) are skipped and reported, so a missing first load can't stop 311 and the rest.
ERROR_STAGE="dbt_run_bronze_gold"
SKIP_MODELS="$(python scripts/unloaded_models.py)"
EXCLUDE=()
if [ -n "$SKIP_MODELS" ]; then
    read -r -a SKIP_LIST <<< "$SKIP_MODELS"
    EXCLUDE=(--exclude "${SKIP_LIST[@]}")
    FAILED_TESTS+="models skipped, source not loaded yet: $SKIP_MODELS"$'\n'
fi
echo "==> 2/10 dbt run --select bronze silver gold ${EXCLUDE[*]}"
( cd dbt && dbt run --select bronze silver gold "${EXCLUDE[@]}" )
BRONZE_STATUS="success"
GOLD_STATUS="success"

# Step 3: dbt test bronze + gold (captured-exit; do not halt)
# Use `cmd || rc=$?` idiom rather than `set +e ; cmd ; set -e` — the latter
# was observed to trip the ERR trap on bash 5.x when the subshell exits
# non-zero; the `|| ...` form is exempt from errexit per POSIX.
ERROR_STAGE="dbt_test_bronze_gold"
echo "==> 3/10 dbt test --select bronze silver gold ${EXCLUDE[*]} (captured)"
DBT_TEST_EXIT=0
( cd dbt && dbt test --select bronze silver gold "${EXCLUDE[@]}" ) || DBT_TEST_EXIT=$?
echo "    dbt test exit code: $DBT_TEST_EXIT"
if [ "$DBT_TEST_EXIT" -ne 0 ]; then
    FAILED_TESTS+="$(python scripts/failing_tests.py dbt/target/run_results.json)"$'\n'
fi

# Step 4: load dbt run_results into raw_dbt_results_raw
ERROR_STAGE="load_dbt_results"
echo "==> 4/10 load dbt results"
python dlt/load_dbt_results.py

# Step 5: dbt run admin
ERROR_STAGE="dbt_run_admin"
echo "==> 5/10 dbt run --select admin"
( cd dbt && dbt run --select admin )
ADMIN_STATUS="success"

# Step 5b: dbt test admin (captured-exit; drift-fail guardrail)
ERROR_STAGE="dbt_test_admin"
echo "==> 5b/10 dbt test --select admin (captured)"
DBT_ADMIN_TEST_EXIT=0
( cd dbt && dbt test --select admin ) || DBT_ADMIN_TEST_EXIT=$?
echo "    dbt admin-test exit code: $DBT_ADMIN_TEST_EXIT"
if [ "$DBT_ADMIN_TEST_EXIT" -ne 0 ]; then
    FAILED_TESTS+="$(python scripts/failing_tests.py dbt/target/run_results.json)"$'\n'
fi

# Step 6: dbt docs generate
ERROR_STAGE="dbt_docs"
echo "==> 6/10 dbt docs generate"
( cd dbt && dbt docs generate )

# Step 7: /metrics page
ERROR_STAGE="metrics_page"
echo "==> 7/10 generate /metrics page"
python scripts/generate_metrics_page.py
if [ -d /var/www/somerville ]; then
    deploy_html portal/metrics.html /var/www/somerville/metrics.html
    echo "    deployed to /var/www/somerville/metrics.html"
fi

# Step 8: /trust page
ERROR_STAGE="trust_page"
echo "==> 8/10 generate /trust page"
python scripts/generate_trust_page.py
if [ -d /var/www/somerville ] && [ -f portal/trust.html ]; then
    deploy_html portal/trust.html /var/www/somerville/trust.html
    echo "    deployed to /var/www/somerville/trust.html"
fi

# Step 8b: refresh portal homepage dynamic content (Plan 15)
# Patches marker-bounded sections of the portal/index.html template into
# portal/build/index.html (the template itself is never written) with current
# row counts, date ranges, ward coverage, limitation count, and last
# pipeline run. Cheap (~200ms).
ERROR_STAGE="homepage_summary"
echo "==> 8b/10 refresh portal homepage summary"
python scripts/generate_homepage_summary.py

# Step 8c: refresh /dashboards listing from apps/*.app.yml metadata (Plan 17)
# Reads each app's `# === DASHBOARD METADATA ===` comment block, builds
# the listing HTML, writes portal/build/dashboards.html from the template.
ERROR_STAGE="dashboards_listing"
echo "==> 8c/10 refresh /dashboards listing"
python scripts/generate_dashboards_listing.py

# Sync the static portal index too — so nav changes land without a manual scp.
if [ -d /var/www/somerville ] && [ -f portal/build/index.html ]; then
    deploy_html portal/build/index.html /var/www/somerville/index.html
    echo "    synced portal/build/index.html → /var/www/somerville/index.html"
fi

# Deploy the regenerated dashboards listing.
if [ -d /var/www/somerville ] && [ -f portal/build/dashboards.html ]; then
    deploy_html portal/build/dashboards.html /var/www/somerville/dashboards.html
    echo "    synced portal/build/dashboards.html → /var/www/somerville/dashboards.html"
fi

# Deploy the ward-map background SVG (referenced by portal/index.html CSS).
# Static asset, regenerated only when dim_ward geometry changes.
if [ -d /var/www/somerville ] && [ -f portal/somerville-wards-background.svg ]; then
    deploy_html portal/somerville-wards-background.svg /var/www/somerville/somerville-wards-background.svg
    echo "    synced portal/somerville-wards-background.svg → /var/www/somerville/"
fi

# Deploy the /chat auth-gated redirect page (Session 50). Static asset
# served by nginx `location = /chat` after Basic Auth; meta-refresh
# kicks the browser to /home so the SPA lands on its Home view
# instead of the SPA-root blank page.
if [ -d /var/www/somerville ] && [ -f portal/chat-redirect.html ]; then
    deploy_html portal/chat-redirect.html /var/www/somerville/chat-redirect.html
    echo "    synced portal/chat-redirect.html → /var/www/somerville/"
fi

# Step 8d: generate /about info page (Prompt 11 Phase E)
# Reads main_bronze.raw_somerville_at_a_glance and emits a static info
# page. Bronze view is replace-mode and updated only when manually
# re-ingested; daily regen is cheap (~100ms) and keeps the page in sync
# with any audit-column / timestamp updates.
ERROR_STAGE="about_page"
echo "==> 8d/10 generate /about info page"
python scripts/generate_somerville_info_page.py
if [ -d /var/www/somerville ] && [ -f portal/about.html ]; then
    deploy_html portal/about.html /var/www/somerville/about.html
    echo "    deployed to /var/www/somerville/about.html"
fi

# Step 9: build limitations index
ERROR_STAGE="limitations_index"
echo "==> 9/10 build limitations index"
python3 scripts/build_limitations_index.py

# Step 9b: profile staleness check (Plan 1b)
# Cheap: ~100ms when current. If stale (schema change or >10% row-count
# delta on any tracked bronze/gold table), step 9c regenerates the
# profile via scripts/profile_tables.py.
ERROR_STAGE="profile_staleness"
echo "==> 9b/10 profile staleness check"
PROFILE_STALE=0
python scripts/check_profile_staleness.py || PROFILE_STALE=1

if [ "$PROFILE_STALE" -eq 1 ]; then
    ERROR_STAGE="profile_regen"
    echo "==> 9c/10 profile stale — regenerating (~6s)"
    python scripts/profile_tables.py --run-id="$RUN_ID"
fi

# Step 9d: regenerate /profile and /erd portal pages (Plan 1b)
ERROR_STAGE="profile_page"
echo "==> 9d/10 regenerate /profile page"
python scripts/generate_profile_page.py
if [ -d /var/www/somerville ] && [ -f portal/profile.html ]; then
    deploy_html portal/profile.html /var/www/somerville/profile.html
fi

ERROR_STAGE="erd_diagrams"
echo "==> 9e/10 regenerate warehouse ERD + semantic-layer diagrams"
python scripts/generate_warehouse_erd.py
python scripts/generate_per_tier_erd.py
python scripts/generate_semantic_layer_diagram.py
python scripts/generate_erd_page.py
if [ -d /var/www/somerville ] && [ -f portal/erd.html ]; then
    deploy_html portal/erd.html /var/www/somerville/erd.html
fi

# Step 10: record run end (success or partial depending on test exits)
ERROR_STAGE="run_end"
if [ "$DBT_TEST_EXIT" -ne 0 ] || [ "$DBT_ADMIN_TEST_EXIT" -ne 0 ] || [ "$SNAP_EXIT" -ne 0 ]; then
    FINAL_STATUS="partial"
else
    FINAL_STATUS="success"
fi
echo "==> 10/10 record run end ($FINAL_STATUS)"
python scripts/pipeline_run_end.py \
    --run-id="$RUN_ID" \
    --status="$FINAL_STATUS" \
    --bronze-status="$BRONZE_STATUS" \
    --gold-status="$GOLD_STATUS" \
    --admin-status="$ADMIN_STATUS"

# Exit 0 on success and on partial; see the header. The status file is what
# raises the alert for a partial run.
printf '%s\nrun %s\n%s' "$FINAL_STATUS" "$RUN_ID" "$FAILED_TESTS" > "$RUN_STATUS_FILE"
FINAL_EXIT=0

echo
echo "===== run complete ====="
echo "    run_id:                           $RUN_ID"
echo "    run_type:                         $RUN_TYPE"
echo "    dbt test exit code (bronze/gold): $DBT_TEST_EXIT"
echo "    dbt test exit code (admin):       $DBT_ADMIN_TEST_EXIT"
echo "    run_status:                       $FINAL_STATUS"
echo "    final exit code:                  $FINAL_EXIT"
exit $FINAL_EXIT
