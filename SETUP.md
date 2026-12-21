# SETUP.md — Environment Setup

Step-by-step setup for the Oxygen MVP on an AWS EC2 instance (Ubuntu 22.04 LTS).

---

## 1. Provision EC2 Instance

In AWS Console → EC2 → Launch Instance:

| Setting | Value |
|---|---|
| AMI | Ubuntu 24.04 LTS (64-bit ARM) |
| Instance type | `t4g.medium` (ARM, 2 vCPU, 4 GB) — or `t3.medium` for x86 |
| Storage | 20 GB gp3 |
| Security group | HTTP (80) inbound from `0.0.0.0/0` only. **Do not open SSH (22) or 3000 publicly** — they ride over Tailscale (see §12). For the very first connection (before Tailscale is up), open SSH (22) to your IP only, and remove the rule once Tailscale is verified working. |

Note the Public IPv4 address.

---

## 2. Connect and Install Docker

```bash
ssh -i your-key.pem ubuntu@YOUR_PUBLIC_IP

# Install Docker
curl -fsSL https://get.docker.com | sh
sudo usermod -aG docker $USER
newgrp docker

# Verify
docker --version
```

---

## 3. Install Oxygen

```bash
bash <(curl --proto '=https' --tlsv1.2 -LsSf https://get.oxy.tech)

# Verify
oxy --version
```

---

## 4. Set Up Python Environment

**Use Python 3.12.** This is the binding constraint across dlt and dbt-duckdb.

```bash
sudo apt update
sudo apt install python3.12 python3.12-venv -y

# Create virtual environment in project root
python3.12 -m venv .venv
source .venv/bin/activate

# Verify
python --version   # Should show 3.12.x
```

---

## 5. Install Python Packages

```bash
pip install "dlt[duckdb]" dbt-core dbt-duckdb python-ulid
```

**Package versions (as of project start):**
- dlt: supports Python 3.9–3.13; install with `[duckdb]` extra for DuckDB destination
- dbt-core: requires ≥ 1.8.x
- dbt-duckdb: requires Python ≥ 3.10, DuckDB ≥ 1.1.x
- python-ulid: added Plan 1a; used by `scripts/pipeline_run_start.py` and `source_health_check.py` for sortable run identifiers

**Do not pin DuckDB separately.** Let dbt-duckdb manage it to avoid version conflicts.

---

## 6. Clone Project

```bash
git clone https://github.com/your-org/civic-pulse.git
cd civic-pulse

# Create data directory for DuckDB file
mkdir -p data
```

---

## 7. Set Environment Variables

Two env vars are required at runtime:

| Var | Value | Used by |
|---|---|---|
| `OPENROUTER_API_KEY` | your OpenRouter API key (since 2026-10-07; was `ANTHROPIC_API_KEY`) | Oxygen Answer Agent (`config.yml`) |
| `OXY_DATABASE_URL` | `postgresql://postgres:postgres@localhost:15432/oxy` | `oxy build`, `oxy serve` (the Postgres container `oxy start` brings up) |

**Put them in `/etc/environment`, not `~/.bashrc` or `~/.profile`.** sshd reads `/etc/environment` via PAM at session setup, so plain `ssh ec2 'cmd'` sees the vars without needing a login-shell wrapper. `~/.bashrc` doesn't work (early-returns for non-interactive shells); `~/.profile` doesn't work (login-shell only). Format is literal `KEY=VALUE` — no `export`, no shell expansion.

```bash
sudo tee -a /etc/environment <<'EOF'
OPENROUTER_API_KEY=your_key_here
OXY_DATABASE_URL=postgresql://postgres:postgres@localhost:15432/oxy
EOF

# Also extend PATH so oxy/airlayer in ~/.local/bin are visible to non-interactive ssh.
# Edit the existing PATH= line in /etc/environment to include /home/ubuntu/.local/bin.
sudo sed -i 's|/snap/bin"|/snap/bin:/home/ubuntu/.local/bin"|' /etc/environment
```

Verify in a fresh ssh session (NOT the one you used to set them — env loads at session start):

```bash
ssh ec2 'echo $OPENROUTER_API_KEY | head -c 6'     # should print sk-or-
ssh ec2 'echo $OXY_DATABASE_URL'                   # should print the postgres URL
ssh ec2 'oxy --version'                            # should resolve oxy on PATH
```

---

## 8. Configure dbt Profile

The repo ships [`dbt/profiles.example.yml`](dbt/profiles.example.yml) as a template. Copy it into place and edit the `path:` for your environment:

```bash
mkdir -p ~/.dbt
cp dbt/profiles.example.yml ~/.dbt/profiles.yml
# edit ~/.dbt/profiles.yml — set `path:` to the absolute DuckDB file location
```

The live `~/.dbt/profiles.yml` is intentionally user-local and is **not** checked into the repo (machine-specific paths). The example file is the canonical template; if its shape changes, update the example, then re-copy on the affected boxes.

The profile name must match the `profile:` field in `dbt/dbt_project.yml`.

Verify dbt can connect:
```bash
cd dbt
dbt debug
```

---

## 9. Configure Oxygen

Create `config.yml` in the project root:

```yaml
models:
  - name: claude
    vendor: anthropic
    model: claude-sonnet-4-6

databases:
  - name: somerville
    type: duckdb
    path: data/somerville.duckdb
```

---

## 10. Start Oxygen

```bash
oxy start
# Launches PostgreSQL in Docker + Oxygen server
# Available at http://YOUR_PUBLIC_IP:3000
```

---

## 11. Run as a Persistent Service (Recommended)

So Oxygen survives SSH disconnects and reboots:

```bash
sudo tee /etc/systemd/system/oxy.service <<EOF
[Unit]
Description=Oxygen server
After=network.target docker.service
Requires=docker.service

[Service]
User=ubuntu
WorkingDirectory=/home/ubuntu/civic-pulse
ExecStart=/home/ubuntu/.local/bin/oxy start --local
Restart=always
RestartSec=10
# Inherit env vars from /etc/environment — keeps the systemd unit and
# non-interactive ssh sessions on the same source of truth. systemd does
# not read /etc/environment by default; EnvironmentFile= does the work.
EnvironmentFile=/etc/environment

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable oxy
sudo systemctl start oxy

# Check status
sudo systemctl status oxy
```

**Why `After=docker.service` + `Requires=docker.service`:** `oxy start` brings up a Docker postgres container as part of its boot. If systemd starts oxy before dockerd is ready (post-reboot), oxy crashes attempting to create the container. The `Requires=` ensures dockerd is up; `After=` orders oxy after it. Verified Session 24 reboot test — oxy comes back ~7 seconds after kernel up, including container recreation against the persistent `oxy-postgres-data` volume.

**Why `--local`:** the `oxy start --local` flag runs in single-workspace mode rooted at the current working directory (the `WorkingDirectory=` line above), with guest authentication and no organization creation. This bypasses Oxygen's multi-workspace onboarding wizard, which currently has no path for connecting to an existing populated DuckDB — the wizard's DuckDB step accepts only CSV/Parquet uploads into a fresh `.db/` directory. For a project arriving with a pre-built medallion DuckDB (this one), `--local` is the supported deployment shape. Multi-workspace mode (`oxy start` without `--local`) is the long-term target for MVP 4's sharing surfaces and public chat via Magic Link auth, but requires either an Oxygen wizard with an "existing DuckDB" option or a programmatic workspace-creation tool. See Session 25 narrative for the customer-feedback writeup.

**Security note on `--local`:** the `--local` flag disables authentication entirely (guest mode). Do not expose `:3000` on a non-loopback interface without a reverse proxy that restricts access. In this deployment, Tailscale serves as the de facto reverse proxy — `:3000` is closed at the AWS security group and reachable only over the Tailnet. MVP 1.5 (planned, see [docs/plans/](../docs/plans/)) adds nginx Basic Auth in front of the SPA for controlled public exposure as an interim solution.

---

## 12. Tailscale Access (private SSH and `:3000`)

After Plan 1 (Tailscale lockdown), public SSH and port 3000 are closed at the AWS security group; all access rides over Tailscale. To connect from a new device:

```bash
# 1. Install Tailscale (mac: brew install --cask tailscale-app | linux: curl -fsSL https://tailscale.com/install.sh | sh)
# 2. Sign in to the same Tailnet (taildee698.ts.net) as the EC2 node
tailscale up                       # follow the auth URL

# 3. SSH via the alias (set up ~/.ssh/config to point oxygen-mvp at the Tailnet hostname)
ssh oxygen-mvp                     # routes via 100.73.216.43 (MagicDNS: oxygen-mvp.taildee698.ts.net)
```

Required `~/.ssh/config` entry:

```
Host oxygen-mvp
    HostName oxygen-mvp.taildee698.ts.net
    User ubuntu
    IdentityFile ~/.ssh/oxygen-mvp-server.pem
    StrictHostKeyChecking no
```

**Tailscale SSH (`--ssh` flag) is intentionally OFF** on the EC2 node. It bypasses OpenSSH's PAM stack, which silently breaks `/etc/environment` env-var loading (PATH/`OPENROUTER_API_KEY`/`OXY_DATABASE_URL` all missing in non-interactive SSH). Re-enable only when there's a real driver (multi-device, teammate) and rebuild the env-var path properly at the same time.

`:3000` (Oxygen chat) is reachable from any Tailnet peer at `http://oxygen-mvp.taildee698.ts.net:3000/`. Public portal at port 80 is intentionally public (`http://18.224.151.49/`).

---

## 13. Portal and nginx

Portal lives at `portal/index.html` in the repo and is deployed to nginx's docroot at `/var/www/somerville/`. The dbt docs at `/docs`, the metrics catalog at `/metrics`, and the project portal at `/` all serve from this nginx.

**Quirks worth knowing:**

- Active site is `sites-enabled/somerville → sites-available/somerville`. The legacy `default` site is **not enabled** — its `root /var/www/html` directive is unused. Don't deploy there. nginx docroot is `/var/www/somerville` (only).
- `/home/ubuntu` is `chmod 755` (was 750 by default). nginx's www-data must traverse it to serve `dbt/target/index.html` from the in-repo location for the `/docs` route. Subdirs like `~/.ssh` keep their own 700.
- Canonical nginx site config lives in repo at [`nginx/somerville.conf`](nginx/somerville.conf). Edit there, then deploy:

  ```bash
  scp nginx/somerville.conf oxygen-mvp:/tmp/somerville.conf
  ssh oxygen-mvp 'sudo cp /tmp/somerville.conf /etc/nginx/sites-available/somerville \
              && sudo nginx -t \
              && sudo systemctl reload nginx'
  ```

- Portal HTML deploy follows the same pattern — `portal/index.html` and `portal/metrics.html` are the in-repo sources; deploy by copying to `/var/www/somerville/`. `run.sh` step 7 deploys `metrics.html` automatically; `index.html` is deployed by hand when changed.

---

## 14. Public chat access (MVP 1.5)

The Oxygen SPA is exposed publicly at `http://<public-ip>/chat`, gated by nginx Basic Auth. The portal hero pill links to `/chat`; visitors get a browser auth prompt and land in the workspace. Tailnet `:3000` direct access stays open in parallel.

To set up on a fresh deployment:

1. **Install apache2-utils** (for `htpasswd`):
   ```bash
   sudo apt-get install -y apache2-utils
   ```

2. **Create the htpasswd file** with a strong random password:
   ```bash
   sudo htpasswd -Bc /etc/nginx/.htpasswd analyst
   # Prompts twice; use a password manager-generated string.
   # -B = bcrypt; -c = create new file.
   ```

3. **Set ownership and permissions** (root readable + writable, www-data readable, world unreadable):
   ```bash
   sudo chown root:www-data /etc/nginx/.htpasswd
   sudo chmod 640 /etc/nginx/.htpasswd
   ```

4. **Add `/chat` + SPA-internal proxies to `/etc/nginx/sites-available/somerville`.** The canonical config lives in repo at [`nginx/somerville.conf`](../nginx/somerville.conf): auth-gate **only `/chat`**; proxy `/api`, `/assets`, `/home`, `/threads`, and `/oxygen-*.{svg,gif,png}` to `localhost:3000` **without auth** (the SPA's streaming agent POST omits credentials, so gating those paths causes a loop). Deploy via the standard pattern from §13.

5. **Reload nginx**:
   ```bash
   sudo nginx -t
   sudo systemctl reload nginx
   ```

6. **Test from an external IP**:
   ```bash
   curl -sI http://<public-ip>/chat                            # expect: 401 Unauthorized
   curl -sI -u "analyst:<password>" http://<public-ip>/chat    # expect: 200 OK
   ```

**To rotate the credential** (whenever someone with access shouldn't have it anymore):
```bash
sudo htpasswd -B /etc/nginx/.htpasswd analyst   # without -c — keeps file, updates password
```
Then inform anyone who had the old credential.

**Why `--local`'s no-auth mode is OK here:** Oxygen runs in `oxy start --local` mode (single workspace, guest authentication, no orgs). The Oxygen help warns not to expose `--local` on non-loopback interfaces without a reverse proxy. nginx Basic Auth + the AWS security group (`:3000` closed publicly) together fill that role.

**What is NOT here:**

- **TLS / HTTPS.** Cleartext over port 80. Acceptable for MVP 1.5 throwaway demos; replaced by MVP 4's Magic Link + HTTPS via Oxygen multi-workspace mode.
- **Per-user accounts.** Single shared credential.
- **Audit log.** nginx access log captures requests but not "which user" since there's only one.
- **Auth on SPA internal paths.** Only `/chat` is gated. `/api`, `/assets`, `/home`, `/threads`, and the `/oxygen-*` branding assets are open to anyone who hits them directly. API-token-burn risk only (no data exposure); see `docs/limitations/chat-auth-basic-cleartext.md`.

The htpasswd file is **not committed** to the repo; `.gitignore` blocks `.htpasswd` and `*.htpasswd` defensively. The password belongs in Gordon's password manager, rotated per the cadence in [`docs/limitations/chat-auth-basic-cleartext.md`](../docs/limitations/chat-auth-basic-cleartext.md).

---

## 15. Pipeline scheduling (Plan 1a)

Three systemd timers manage the pipeline:

1. **`pipeline-refresh.timer`** — daily at 6 AM Eastern. Runs
   `./run.sh daily`. Full SODA pull, dbt run + tests, admin rebuild,
   /docs+/metrics+/trust+/profile+/erd regen, end-of-run
   observability record.
2. **`source-health-check.timer`** — hourly on the hour. Pings the
   SODA endpoint, appends one row to
   `main_admin.fct_source_health_raw` with reachability, source row
   count, and `rowsUpdatedAt`.
3. **`profile-tables.timer`** (Plan 1b) — Sunday at 2 AM Eastern.
   Runs `scripts/profile_tables.py` for a full re-profile of bronze +
   gold columns and refreshes the `/profile` portal page. Within run.sh,
   a cheap staleness check (`scripts/check_profile_staleness.py`)
   triggers an interim profile regen if the warehouse schema changes
   or a tracked table moves by more than 10% in row count.

Both units explicitly do **not** depend on `oxy.service` — dlt and dbt
write to DuckDB directly, and Oxygen reads concurrently. Coupling the
timers to oxy.service would block scheduled refreshes whenever Oxygen
restarts.

Unit files live in the repo at `systemd/`. To install on a fresh
deployment:

```bash
sudo cp systemd/*.service systemd/*.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now \
    pipeline-refresh.timer \
    source-health-check.timer \
    profile-tables.timer
```

Verify schedules:

```bash
sudo systemctl list-timers --all | grep -E 'pipeline-refresh|source-health'
```

Manual invocation (bypasses the scheduler):

```bash
sudo systemctl start pipeline-refresh.service
# or, for ad-hoc runs:
./run.sh manual
```

Inspect recent results from the warehouse:

```bash
# last 10 pipeline runs
.venv/bin/python -c "import duckdb; print(duckdb.connect('data/somerville.duckdb', read_only=True).execute('SELECT run_id, run_started_at, run_status, run_duration_seconds, records_fetched FROM main_admin.fct_pipeline_run_raw ORDER BY run_started_at DESC LIMIT 10').df())"

# last 10 source-health checks
.venv/bin/python -c "import duckdb; print(duckdb.connect('data/somerville.duckdb', read_only=True).execute('SELECT check_id, checked_at, check_status, source_row_count, hours_since_source_update FROM main_admin.fct_source_health_raw ORDER BY checked_at DESC LIMIT 10').df())"
```

---

## Run Order (Important)

**Before any work on EC2, pull first:** `cd ~/civic-pulse && git pull origin main`. GitHub `main` is the source of truth — EC2 is downstream. See CLAUDE.md "Session Start on EC2" for details.

The pipeline has a single entry point: **`./run.sh`** at the repo root. Never invoke `dlt`, `dbt`, or `oxy` directly from the shell — `run.sh` activates the project venv, enforces the right order, captures the dbt-test exit code without halting, records run-level observability into `main_admin.fct_pipeline_run_raw`, and ends with admin-table population plus `/docs`+`/metrics`+`/trust` regeneration.

```
./run.sh           # run_type=manual (default)
./run.sh daily     # what systemd's pipeline-refresh.service passes
```

The stages (full list in ARCHITECTURE.md §Run Order):

0. `pipeline_run_start.py` → `RUN_ID` (Plan 1a)
1. `dlt/somerville_311_pipeline.py $RUN_ID` *(full pull + merge on `id`)*
2. `dbt run --select bronze gold`
3. `dbt test --select bronze gold` *(captured-exit; does not halt)*
4. `dlt/load_dbt_results.py`
5. `dbt run --select admin`
5b. `dbt test --select admin` *(captured-exit; drift-fail guardrail)*
6. `dbt docs generate`
7. `generate_metrics_page.py` + deploy
8. `generate_trust_page.py` + deploy + sync `portal/index.html`
9. `build_limitations_index.py`
9b. `check_profile_staleness.py` (Plan 1b)
9c. `profile_tables.py` (conditional, only if 9b stale)
9d. `generate_profile_page.py` + deploy `portal/profile.html`
9e. `generate_warehouse_erd.py` + `generate_semantic_layer_diagram.py` + `generate_erd_page.py` + deploy `portal/erd.html`
10. `pipeline_run_end.py --run-id=$RUN_ID --status=$FINAL_STATUS ...` (Plan 1a)

Final exit code = the captured `dbt test` exit (max of bronze/gold and admin) so a failing test surfaces but admin tables, the trust page, and the run record still get populated.

DuckDB only allows one writer at a time, so don't run `oxy build` or other DuckDB-writing operations in parallel with `./run.sh`. Oxygen's runtime opens connections lazily so coexistence with the timer is fine. See `ARCHITECTURE.md` for the file locking constraint.

---

## Verify Everything Works

```bash
ssh oxygen-mvp 'cd ~/civic-pulse && ./run.sh'    # full pipeline, end-to-end
curl http://18.224.151.49/                       # portal (public)
curl http://18.224.151.49/docs/index.html        # dbt docs
curl http://18.224.151.49/metrics                # metrics catalog
ssh oxygen-mvp 'curl -sI http://localhost:3000'  # Oxygen chat (Tailnet only — won't work from public internet)
```

---

## Reference Links

- Oxygen Install: https://oxy.tech/docs/guide/deployment/install-oxy.md
- Oxygen AWS Guide: https://oxy.tech/docs/guide/deployment/hands-on/aws.md
- dbt-duckdb PyPI: https://pypi.org/project/dbt-duckdb/
- dlt PyPI: https://pypi.org/project/dlt/
