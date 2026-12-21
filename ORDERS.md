# ORDERS — Civic Pulse work inbox

New work arrives here as `## <YYYY-MM-DD>-<id> [OPEN] <title>` sections, appended at the bottom. Whoever builds
(a box session or a cloud session with this repo) pulls, works every OPEN order oldest first, and moves it
`[OPEN]` → `[DOING]` → `[DONE <commit>]`, or `[BLOCKED]` with what's needed, writing the reply under the order.
New sources use the Yu Bei checklist (`docs/yu-bei.md`), ids `yb-<source>`. Tech-debt orders from audits use `td-`.
This is Civic Pulse only: nothing here touches Gordon's personal warehouse (stack-in-a-box METHODOLOGY R21).

## 2026-11-20-td-1 [OPEN] Freshness tests and a stated schedule for every source
From `docs/audits/2026-11-20-warehouse-quality.md` C1/C2. Add dbt source freshness to every bronze source at its real
cadence (311 daily; crime and citations monthly, both now ending 2026-10-19; at-a-glance and the survey on their
publish schedule). Put at-a-glance and the survey in `run.sh` or a timer with the schedule written down. A stale source
must show on /trust and in the run alert. Verify on the box.

## 2026-11-20-yb-permits [BLOCKED] Switch permits to the live dataset nneb-s3f7
From the audit C1 and Thirsty Scholar (2026-11-20). `dlt/somerville_permits_pipeline.py` reads `vxgw-vmky`, which stopped
at 2023-05-15. Replace with `nneb-s3f7` (Applications for Permits and Licenses) through the Yu Bei checklist, into the new
silver layer. Blocked on Gordon: (1) may permit addresses appear in gold / the public MCP snapshot, or are they removed in
silver like other personal data? (2) keep the 2015-2023 history from `vxgw-vmky` alongside?

## 2026-11-20-td-2 [OPEN] Silver layer for 311 (R19), gold names kept as views
From the audit C3/C5. Build silver for 311: typed, deduped, keyed to conformed dimensions (date, ward, Census block,
street name from Census TIGER, request type, status), `quality` column with unit-tested rules, plausibility bounds,
silver→gold reconciliation and known-answer tests. Move the dimensions to silver. Keep every current gold table name
as a view over silver so the MCP snapshot, evals and Wheelhouse keep working. Then crime, citations, permits.

## 2026-12-20-yb-council [OPEN] City Council record and councilor voice, as sources for councilor pages
Gordon, by voice, 2026-12-20: "I pretty much want everything the city publishes." Goal: one page per councilor,
stamped from a single template like the TUB race analyzer. Make Jesse Clingan's (Ward 4) page really good first, then
stamp out the rest. What each councilor says publicly is the telemetry of what they think the problems are; their
ward's data shows what they're on the hook for. The page shows the gap between the two. Each source goes through the
Yu Bei checklist (`docs/yu-bei.md`), separately:
1. **Legistar** (somervillema.legistar.com, public web API): matters (orders and resolutions) with sponsors, votes,
   agendas, minutes, and links to the meeting video (Granicus, somervillema.granicus.com). Check whether the video has
   captions or transcripts and how far back the minutes go.
2. **Councilor newsletters**: one row per issue, tagged by councilor. Two found so far: Ben Wheeler's email list and
   Jon Link's Substack (jonforsomerville.substack.com). Ninja is finding the rest: the-wong-way
   `ninja/somerville-councilors/dossier.md`, commission NJC-20261220-somerville-councilors. Gordon signs up at his
   desk with a dedicated address.
3. **City budget book**: as tables (department, program, line item, fiscal year). Gordon: "a well-crafted digital
   document, and yet it's still hard to use." Ben Wheeler chairs Finance.
4. **Inventory of everything the city publishes** (city news and newsletters, open data, boards and commissions
   minutes, City TV), ranked by usefulness to councilor pages, before building further.
Councilor-to-ward mapping (2026): at large Link, Mbah, Strezo, Wheeler; Ward 1 McLaughlin, Ward 2 J.T. Scott,
Ward 3 Ewen-Campen, Ward 4 Clingan, Ward 5 Sait, Ward 6 Davis, Ward 7 Hardt.
**Process is not optional** (Gordon 2026-12-20: "I do want all of it. However, I need assurances that we are following
our standard data engineering processes"). Each source becomes its own `yb-<source>` order with every "What the order
must contain" field filled in, then goes through the full Yu Bei build checklist and the box verification (R15 raw-SQL
cross-check, known-answer evals). STANDARDS.md gates apply: freshness tests at the real cadence, personal data removed in
silver (newsletter free text, names in minutes), limitations entries, and the source shown on /trust. No source ships
on a shortcut. Anything a source can't meet goes to `[BLOCKED]` with the reason. Order of work: inventory first, then
Legistar, then newsletters, then the budget book.
**Keep originals in S3** (Gordon 2026-12-20: "anything we download once, unless it changes, we might as well just
store in S3. It's so cheap."): every file a pipeline downloads (PDFs, newsletter issues, minutes, API pages) also goes
as-is to `s3://wongway-knowledge/civic-pulse/raw/<source>/<date>/`, before parsing. Write it once and never overwrite
it. When a source republishes a file, store a new dated copy. Bronze must be rebuildable from S3 alone. The same rule
applies to existing sources from now on (add it to `docs/yu-bei.md` build checklist step 2).
**Further sources for the inventory** (cheap to add, same process): MAPC DataCommon, the state (DESE) school-by-school
data, MBTA ridership and bus performance, the assessor's property records, and OCPF campaign finance for each
councilor.

## 2026-12-20-vacancy [OPEN] Vacant storefronts report: commercial only, scored, by ward
Gordon, by voice, 2026-12-20. Nobody has built a single map of empty storefronts. This would be Civic Pulse's own
report ("our particular view on it"), and every ward councilor and Main Streets group cares about it.
- **Scope: commercial ground floors only.** No residential vacancies anywhere: an address-level map of empty homes
  invites break-ins and squatting.
- **Foundation: borrow from Living Boston, don't fork it.** Use their rules engine and their certainty vocabulary
  (observed / correlation / inferred, with the evidence attached). They already pull Somerville's permits and licenses.
  They don't build vacancies, so this report is ours.
- **Method: an evidence ladder; automate as much as possible.**
  1. Universe: every ground-floor commercial parcel, from the assessor's land-use codes.
  2. Signs of life: active business licence, recent permit, open Google Places listing. Their absence is the
     suspect list. Add LoopNet "for lease" listings.
  3. Street View image per suspect address, with a vision model checking for papered windows or for-lease signs.
     Places API "permanently closed" flags too. Note how old each image is.
  4. Recovery signals: new permits, licence filings, opening announcements. "Vacant, but a permit was just filed" is
     the most interesting status.
  Every address gets a confidence score and its evidence, not a yes/no.
- **Test cases:** The Biscuit, 406 Washington St (closed end of 2019, still empty). 10 Prospect St (about 196,500 sq ft of
  vacant lab and office space). Pilot area: Union Square plus the Washington St stretch where the Biscuit is. The
  Biscuit is near Porter, not in Union Square. **Blind test** (Gordon 2026-12-20): build the first map without asking
  him which places are empty. He knows quite a few empty storefronts and will check the map against them afterwards,
  so his list acts as the holdout set. Then tune and stay automated.
- Each new source (assessor, Places, Street View, LoopNet) gets its own `yb-` order under the standard process, and
  its raw files go to S3 as in yb-council.

**Reply (Chief, 2026-12-21): started with the assessor.** Order `2026-12-21-yb-assessor` (below) is the first source:
built and tested off the box. The FY2025 parcel file gives 592 commercial and 251 mixed-use properties, 843 together,
by ward 1:158, 2:211, 3:116, 4:75, 5:84, 6:138, 7:61. Both test cases are in it: The Biscuit (406 Washington St) is
still a restaurant parcel to the assessor (use 3260, Ward 2), and 10 Prospect St is 196,495 sq ft (use 3420, Ward 2).
The blind test is kept: no list of empty places was used or asked for. Next: the "ground-floor commercial" rule (the
question in yb-assessor), then step 2's signs of life. Licences and permits are already loaded; Google Places and
LoopNet each get their own yb- order, and LoopNet needs Gordon's call first because its terms forbid scraping.
Model (same patch set): `model/ontology.yaml` puts Property in `main_silver.stg_assessor_parcels`. Its identity is
`prop_id`, the assessor parcel id (condo units each have one); Property is located in Ward 0..1 (3 without a point).
Councilor goes into `main_gold.dim_councilor`. `python3 scripts/build_model.py` passes: 28 kinds, 24 relationships,
30 measures, 9 rules; the two "no storage home" findings are gone. The Rosetta file in The-Wong-Way still needs
`--rosetta` from a session that has that repo.

## 2026-12-20-kmap [OPEN] Knowledge production map under /admin (Gordon only)
Gordon, by voice, 2026-12-20: "build my own version [of the Knowledge Production Map] for Civic Pulse ... under an admin
space. It doesn't have to be totally public." He also said it has to be "structurally sound": a table of pairs of data
sources and knowledge products, and the map is drawn from those pairs.
- Built and committed: `portal/admin/knowledge-map/` holds `sources.csv` (24), `products.csv` (13) and `pairs.csv`
  (48, source_id/product_id/role primary|context). `index.html` draws the map from the three CSVs. Keys checked: no
  orphans, no duplicates, every pair resolves.
- **To do on the box:** deploy the folder to `/var/www/somerville/admin/knowledge-map/`. The `/admin` location is
  already Tailnet-only. Check `/admin/knowledge-map/` renders, then add it to the deploy step so it stays in sync.
- **Next, structural:** load the three CSVs as dbt seeds into `admin` (`dim_data_source`, `dim_knowledge_product`,
  `bridge_source_product`) with relationship and unique tests, so the map is generated from the warehouse and the
  statuses come from real pipeline state (loaded/fresh) rather than hand-typed values.
- Each knowledge product has a Work card (project-somerville-civic-analytics) that points back here.

## 2026-12-21-inv-city [DONE] Inventory of everything Somerville publishes, ranked for councilor pages
Split out of `2026-12-20-yb-council` (item 4); comes first. Not a source build: one table, no pipeline.
- **Output:** `docs/city-inventory.md` plus `docs/city-inventory.csv` (columns: source_id, name, publisher, url,
  format, cadence, history_from, personal_data, use_for_councilor_pages 1-5, cost_to_add 1-5, notes). Seed rows from
  `portal/admin/knowledge-map/sources.csv` so the ids match; add the new ones there too.
- **Look at, at least:** somervillema.legistar.com (matters, votes, agendas, minutes); somervillema.gov/meetingdocs
  (boards and commissions: agendas, minutes, CART transcripts, video, all on one listing); Granicus video; City TV;
  city news and newsletters; data.somervillema.gov (its data.json lists every dataset); the budget pages
  (somervillema.gov/budget, ClearGov); YTD budget reports; Capital Investment Plan lists; MAPC DataCommon; DESE;
  MBTA; assessor; OCPF.
- **Name clash to check:** a project already publishes "CivicPulse" AI meeting summaries for Somerville
  (civic-pulse.github.io/somerville-ma). Record what it covers (it may be a source of transcripts) and flag the name
  clash in the reply for Gordon.
- **Done when:** every row has all columns, the top 10 by use/cost are named in the reply, and each top-10 row says
  which `yb-` order it becomes.
**Done 2026-12-21 (Chief, cloud):** `docs/city-inventory.csv` (37 sources, all columns) and `docs/city-inventory.md` (top 10,
  each with its order; new orders proposed: `yb-meetingdocs`, `yb-ocpf`, and `yb-opentowns` after asking OpenTowns). 13 new
  ids added to the knowledge map's `sources.csv` with 11 pairs. History dates marked "check" are unverified.

## 2026-12-21-yb-legistar [DOING: built and tested off the box; waits for a session as ubuntu to apply and run the first load] Legistar: City Council matters, sponsors, votes, meetings
Yu Bei order for item 1 of `2026-12-20-yb-council`. Work after `inv-city`.
- **Who / question:** Gordon's councilor pages (Jesse Clingan, Ward 4, first): what each councilor sponsors, how they
  vote, which committees they sit on, what gets referred and what stalls.
- **Source:** City of Somerville on Granicus Legistar. Web UI somervillema.legistar.com. The public Legistar Web API
  (webapi.legistar.com/v1/somervillema/...: bodies, events, eventitems, matters, mattersponsors, votes, persons) is the
  expected route; it refused a cloud request on 2026-12-21 (403 at the CDN), so **test it from the box first**. If the
  box is refused too, mark this order `[BLOCKED]` with the response, don't scrape the UI without Gordon's yes.
  Public, no auth. Licence: public record (state the city's terms in the reply).
- **Freshness:** new matters each regular meeting (twice a month, plus committees). Incremental by `LastModifiedUtc`
  daily; matters change status after they are filed, so re-pull changed ones (merge on id) and keep each load (R10).
- **Grain and keys:** one row per matter (`MatterId`, file number like 26-0005), per event (`EventId`), per event item,
  per vote (event item x person), per sponsor (matter x person). Times in America/New_York as the city gives them.
  Geography: none in the data; ward comes from the councilor (councilor-to-ward table in `yb-council`) and from
  addresses in matter titles (later, not this order).
- **Personal data:** councilors are public officials (names stay). Residents named in matter titles (claims,
  appointments, licences, abutters) are removed from silver free text; keep the matter type.
- **Names:** slug `legistar`; bronze `main_bronze.raw_legistar_<entity>_raw`; silver `stg_legistar_matters`,
  `stg_legistar_events`, `stg_legistar_votes`, `stg_legistar_sponsors`, `stg_legistar_persons`. Conformed: `dim_date`;
  a new `dim_councilor` (person, seat, ward, term) seeded from the city council page, checked against Legistar persons.
- **Originals:** each API page as-is to `s3://wongway-knowledge/civic-pulse/raw/legistar/<date>/` (yb-council rule).
- **Quirks to check and record:** how far back matters go; whether votes are filled for every meeting; agenda and
  minutes PDFs (links only in this order); video links to Granicus.
- **Evals:** at least two known answers, e.g. who sponsored matter 26-0005 and the date of the 2026-01-02 organizational
  meeting.

**Reply (Chief, on the app server, 2026-12-21; built in a scratch copy because this login can't write ~/civic-pulse or push):**
- **API from the box: works.** 200, no auth (the cloud's 403 came from the CDN). Top-level `/eventitems`, `/votes` and
  `/mattersponsors` are refused ("Access Denied"), so children are read through their parents. List pages cap at 1,000
  rows. Requests take 0.2-0.6 s each. Licence: public record, no terms published on the API or legistar.com pages I read.
- **Quirks:** matters back to 2009-11-12, events back to 2010-01-04. Votes are filled for roll calls: 113 of 161 past
  meetings in the test window have vote rows; items without a pass/fail flag have none. **An event's last-modified time
  doesn't move when votes are entered** (event 4114 of 12-17: modified 11-14, votes entered 12-21), so every run
  re-reads items and votes from 60 days back to 14 days ahead. Agendas, minutes and video are links only. `EventVideoPath`
  is empty everywhere (dlt drops the column).
- **Built:** `dlt/somerville_legistar_pipeline.py` (7 entities; append, every load kept; every API page to S3 write-once;
  row counts checked; refuses the multi-hour first load unless `--first-load`), 7 bronze views + schema (every column
  described, natural keys at warn, freshness 26 h / 50 h on matters and events), silver `stg_legistar_persons`
  (contact fields dropped), `stg_legistar_matters` (newest version; titles that name residents removed),
  `stg_legistar_events`, `stg_legistar_sponsors`, `stg_legistar_votes`; seed `councilors` (city council page) and gold
  `dim_councilor`. Unit tests for redaction/newest version and for votes; singular tests for vote grain, no resident
  titles and known answers; evals l01-l02; two limitations entries.
- **run.sh:** step 1c2 Legistar (captured: a refusal never stops 311), 1c3 `dbt seed`, and steps 2-3 now build and test
  `bronze silver gold` (silver was not built daily; `dim_councilor` and fresh votes need it). CLAUDE.md updated.
- **Test load** (scratch copy, since 2025-12-01, S3 off): bodies 32, persons 500 (the full list), matters 1,875,
  sponsors 965, events 161 (+31 in the window), event items 4,469, votes 5,788, all matching the API. dbt build: PASS 72,
  WARN 1 (406 votes on matters introduced before the window: expected, documented), ERROR 0. Unit tests PASS 3.
  Freshness PASS.
- **R15:** matters 1,875 distinct in bronze = 1,875 silver; votes 5,788 (item x person) = 5,788; Aye 5,215 = 5,215.
  Quality: votes ok 5,777, missing 11 (no vote value); everything else ok. Titles removed: 755 by type, 121 by
  appointment/claim/abutter pattern; 999 kept.
- **Known answers:** 26-0005 sponsor Lance L. Davis; 2026-01-02 City Council Organizational Meeting at 10:30 AM. Both
  PASS. All 11 councilors match their Legistar names. Jesse Clingan (Ward 4) in the window: 84 matters sponsored,
  398 votes, 0 nays.
- **To apply (as ubuntu, between runs, after the assessor step in yb-assessor):**
  ```
  cd ~/civic-pulse && .venv/bin/python dlt/somerville_legistar_pipeline.py --first-load   # since 2020-01-01; about 2-3 hours
  cd dbt && ../.venv/bin/dbt seed && ../.venv/bin/dbt build --select councilors+ raw_legistar_persons+ raw_legistar_matters+ raw_legistar_matter_sponsors+ raw_legistar_events+ raw_legistar_event_items+ raw_legistar_votes+
  ```
- **For Gordon:** (1) history: 2020 onward (default) or from 2009 (several more hours once)? (2) the title redaction is by
  type plus a pattern, so a resident named in an Order or Resolution title stays: acceptable, or redact those too?

## 2026-12-21-yb-newsletters [OPEN] Councilor newsletters, one row per issue
Yu Bei order for item 2 of `2026-12-20-yb-council`. Work after `yb-legistar`.
- **Who / question:** councilor pages: what each councilor says the problems are, in their own words, over time.
- **Source:** each councilor's own list. Known so far: Ben Wheeler's email list; Jon Link's Substack
  (jonforsomerville.substack.com, public RSS at `/feed`). The rest come from Ninja (the-wong-way
  `ninja/somerville-councilors/dossier.md`). Email lists arrive at a dedicated inbox Gordon signs up with at his desk;
  that inbox and its credential are **not set up yet**, so the email part is `[BLOCKED]` on Gordon until he does.
  Start with public RSS/web archives only.
- **Freshness:** irregular, roughly weekly to monthly per councilor. Incremental by issue URL or message id; an issue
  edited after sending keeps the first copy and stores the new one as a new dated original.
- **Grain and key:** one row per issue (councilor, published_at, url or message id). Text kept in bronze only.
- **Personal data:** newsletters name residents and small businesses. Silver keeps councilor, date, title, topic tags
  and a link; free text with names of private people does not leave bronze.
- **Names:** slug `newsletters`; bronze `raw_councilor_newsletters_raw`; silver `stg_councilor_newsletters`;
  conformed `dim_councilor`, `dim_date`.
- **Originals:** every issue (HTML or .eml) to `s3://wongway-knowledge/civic-pulse/raw/newsletters/<date>/`.
- **Quirks:** Substack paywalled posts (store the public part only); a councilor with no newsletter gets a row in
  `dim_councilor` saying so, not a gap.

## 2026-12-21-yb-budget [OPEN] City budget book as tables
Yu Bei order for item 3 of `2026-12-20-yb-council`. Work after `yb-newsletters`.
- **Who / question:** councilor pages and a budget explorer (knowledge map `kp_budget`): where the money goes by
  department and program, year over year, and what each ward is on the hook for. Ben Wheeler chairs Finance (verify the
  current chair in the reply).
- **Source:** City of Somerville Finance Department. somervillema.gov/budget links the FY27 and FY26 digital budget books
  on ClearGov and an FY27 PDF. Prefer a structured route (ClearGov export or CSV) over parsing the PDF; say which was
  used and why. Also on the Finance page: year-to-date budget reports (PDF) and Capital Investment Plan project lists.
  Somerville Public Schools publishes its own FY27 budget book (somerville.k12.ma.us); in scope as a second table, same
  order. Public, no auth.
- **Freshness:** yearly (proposed in spring, adopted by the end of June), plus amendments; YTD reports monthly. Load
  every fiscal year available; a re-issued book is a new dated original, and silver keeps `stage` (proposed / adopted /
  amended).
- **Grain and key:** one row per fiscal year x stage x department x program x line item, amount in dollars. Personal
  data: none expected; salary lines that name one person are rolled up to the position title.
- **Names:** slug `budget`; bronze `raw_city_budget_raw`, `raw_school_budget_raw`; silver `stg_city_budget_lines`,
  `stg_school_budget_lines`; conformed `dim_fiscal_year` (new), `dim_department` (new).
- **Originals:** every PDF and export to `s3://wongway-knowledge/civic-pulse/raw/budget/<date>/`.
- **Check:** totals in silver match the book's stated totals per department and in all (FY26 operating budget passed at
  $380.1 million; FY27 proposed at $394 million). Off by more than rounding = `invalid`, and the order stays open.

## 2026-12-21-rename [OPEN] Retire the oxygen-mvp name: repo, folder, units
Gordon 2026-12-21: "retire the oxygen-mvp name. its no long that"; "keep civic pulse". Scope he picked: docs and instructions,
GitHub repo rename, server folder and remotes, and dropping Oxygen (next order).
1. **GitHub** (Gordon, github.com Settings > rename; the cloud proxy refuses repo-settings writes): `ironmonkey88/oxygen-mvp` ->
   `ironmonkey88/civic-pulse`. GitHub redirects the old address, so clones and wong-way-server `compose.yml` (civic-pulse-mcp
   build URL) keep working; update them to the new name afterwards (compose.yml is a wong-way-server change: Gordon's yes).
2. **Folder on the box**, without breaking anything: `mv ~/oxygen-mvp ~/civic-pulse && ln -s civic-pulse ~/oxygen-mvp`, between
   runs (not 05:30-07:00 New York). The link keeps every systemd unit, the venv's absolute shebangs and the warehouse lock path
   working. Then, in one later change: rewrite `/home/ubuntu/oxygen-mvp` -> `/home/ubuntu/civic-pulse` in `systemd/*`,
   `run.sh`, scripts and nginx, reinstall the units, rebuild the venv, and only then remove the link.
3. **Remote:** `git -C ~/civic-pulse remote set-url origin https://github.com/ironmonkey88/civic-pulse.git` after step 1.
4. **Docs:** replace `oxygen-mvp` as the project's name across this repo (about 120 files; history files under docs/sessions,
   docs/log-archive and docs/prompts keep the old name, they are a record). The-Wong-Way has about 50 mentions: project file,
   handoffs, index; the frozen board and logs stay as written.
**Progress 2026-12-21 12:09 ET:** steps 1-3 done. GitHub reports `ironmonkey88/civic-pulse`; on the box `~/civic-pulse` is the
folder, `~/oxygen-mvp -> civic-pulse` the link, origin points at the new URL (Gordon ran it 17:03 UTC). Knowledge map deployed to
`/var/www/somerville/admin/knowledge-map/` in the same command (returns 200, but `/admin/` is public: gating it is a Caddyfile
change awaiting Gordon's yes). Left: the unit/path rewrite and removing the link, compose.yml, and step 4.
**Done when:** the repo, the folder and every live unit use civic-pulse, the old name appears only in history files, and a full
`./run.sh` plus `curl https://somerville.thewongway.co/` (200) pass after the move.

**Reply (Chief, on the app server, 2026-12-21): steps 2 and 4 are written as patches; compose.yml is drafted and waits for
Gordon's yes.**
- **Step 2 (commit "rename step 2"):** `/home/ubuntu/oxygen-mvp` -> `/home/ubuntu/civic-pulse` in 29 files: 10 systemd
  units, 10 scripts, 7 dlt pipelines, nginx/somerville.conf, dbt/profiles.example.yml, evals/run_eval.py. The installed
  units matched the repo before the change. `systemd-analyze verify` clean. The lock is the same file through the
  link, so old and new units still exclude each other. **Keep the link** until (1) the venv is rebuilt (23
  `.venv/bin` scripts have `#!/home/ubuntu/oxygen-mvp/.venv/...`), (2) `/etc/systemd/system/oxy.service`, which is
  not in this repo and runs from the old path, is retired by no-oxygen, and (3) the live nginx site (line 44 alias)
  is reinstalled from the repo file.
- **Step 4 (commit "rename step 4"):** the name in 13 current docs, GitHub URLs and box paths. Kept on purpose:
  - the `ssh oxygen-mvp` alias in Gordon's Mac `~/.ssh/config`, and the settings.json rules matching it
  - the dead Tailscale name; all its remaining uses are Oxygen SPA links that no-oxygen removes
  - AWS resource and key names, and Mac paths
  - dated records (LOG.md, handoffs, migration notes, plans, audits, design reviews), same rule as docs/sessions
- **compose.yml (wong-way-server, needs Gordon's yes):** a 3-line patch points the `civic-pulse-mcp` build at
  `ironmonkey88/civic-pulse.git`, at the same pinned commit `2391bd6` (it exists in the renamed repo), plus the
  README and Caddyfile comments. The image tag is unchanged, so applying it rebuilds and restarts nothing.
- **Correction to the 12:09 note:** `/admin/` is no longer public; `/admin/*` returns 302 to sign-in (checked 2026-12-21).
- **To apply step 2 (as ubuntu, between runs, after `git am`):**
  ```
  sudo cp ~/civic-pulse/systemd/*.service /etc/systemd/system/ && sudo systemctl daemon-reload
  sudo cp ~/civic-pulse/nginx/somerville.conf /etc/nginx/sites-available/somerville && sudo nginx -t && sudo systemctl reload nginx
  # later, when oxy.service is gone: rebuild .venv in ~/civic-pulse, then rm ~/oxygen-mvp
  ```

## 2026-12-21-no-oxygen [OPEN] What still runs on Oxygen, then retire it
Gordon 2026-12-21: drop Oxygen from the stack (Oxygen is no longer actively developed; since 2026-10-20 its parts are being
replaced, starting with the rat-complaints board on dbt Charts).
1. **Inventory first, change nothing:** on the box, list every process, unit, container, port and config that is Oxygen (`oxy`
   binary, `oxy start`/`serve`, its Postgres container, the Answer Agent, Data Apps under `apps/`, semantic `.view.yml`/
   `.topic.yml`, `/chat` route, `config.yml`). For each: still used by whom, replacement (dbt Charts board, civic-pulse-mcp,
   ktx semantic layer per the 2026-11-16 decision), or nothing.
   Keep `semantics/views/*.view.yml` and `semantics/topics/`: they stay the measure source (read by `scripts/build_model.py`)
   until CP-8 moves the measures to ktx (Gordon 2026-12-21: "ktx stays the plan; yml for now").
2. Write the inventory as the reply here and stop for Gordon's go-ahead on what to switch off (a route or a service going away
   is a wong-way-server change too).
3. Then: retire the Oxygen docs (STACK.md Oxygen sections, the MVP sequence in MVP.md/BUILD.md, docs/oxygen-docs mirror) to
   `docs/history/`, and rewrite the stack table in CLAUDE.md around dlt, DuckDB, dbt, dbt Charts and the MCP server.

## 2026-12-21-build-page [OPEN] Build page under /admin/build/ (what's loaded, plus the KPM)
Gordon 2026-12-21: "just like for race analyzer, add a build/admin page so we can easily see what's loaded. include the KPM".
- Built in the cloud: `portal/admin/build/index.html` (stats, what's loaded per raw table with row count and last load and its
  SQL, source freshness checks, sources by status with filters, products and what feeds them, the stack) and
  `scripts/generate_build_status.py`, which syncs `portal/admin/**` to `/var/www/somerville/admin/` and writes
  `admin/build/status.json` read-only from the warehouse. Tested against a throwaway DuckDB; page rendered with no errors.
- `systemd/dashboard-refresh.service` gains a second ExecStart for it (every 15 min, shared warehouse lock). This also
  closes the kmap order's "add it to the deploy step".
- **To do on the box:** `git pull`, reinstall the unit (`systemd/install.sh` or `sudo cp` + `daemon-reload`), run it once:
  `sudo systemctl start dashboard-refresh.service`, then check `https://somerville.thewongway.co/admin/build/` signed in
  (302 signed out) shows real row counts. If a raw table has no `_dlt_load_id`, its last load shows a dash: fine.

**Reply (Chief, on the app server, 2026-12-21, updated after the Ontology and Measures pages landed):** the box steps
need `ubuntu` and sudo, which this login doesn't have, so they are still to do. What I could check:
- `scripts/generate_build_status.py` run against a copy of the live warehouse (taken under the shared lock, output to
  a scratch web root): 16 raw tables with real row counts and last loads (9 live today, plus the new assessor and
  Legistar loads from the test), last run `success` 2026-12-21 11:00 UTC, 6 source-health rows, 9 static admin files
  synced. `raw_somerville_wards_raw` has no `_dlt_load_id`, so its last load shows a dash, as expected.
- **All three pages rendered headless** (Chromium via Playwright, served locally): `/admin/build/`, `model.html`
  (Ontology) and `measures.html` (Measures) load with no script errors and show real numbers: 311 at 1,249,407 rows,
  Legistar votes 5,788, assessor 19,013, Property in `stg_assessor_parcels`, both KPI measures. The only failed request
  is `/_admin/link.js`, which the live server provides (admin footer link) and a local server doesn't.
- Live: `/admin/build/` is not deployed yet (no `/var/www/somerville/admin/build/`). `/admin/*` returns 302 to Google
  sign-in. The note in the rename order that `/admin/` was public is out of date.
- Added in this patch set: the assessor and Legistar raw tables map to `src_assessor` and `src_legistar`; the
  knowledge map marks both `built`. The path rewrite in the rename patch also covers the new ExecStart line.
- Still to do as ubuntu after applying:
  ```
  sudo cp ~/civic-pulse/systemd/dashboard-refresh.service /etc/systemd/system/ && sudo systemctl daemon-reload
  sudo systemctl start dashboard-refresh.service
  ```
  Then check `/admin/build/`, `model.html` and `measures.html` signed in.

## 2026-12-21-kpi-latest [DONE in the patch 'kpi-latest: ...'; /metrics deploy waits for the box] City indicators: a real "latest value" measure
Gordon 2026-12-21 ("Add a real latest-year measure"): `somerville_kpis.latest_value_for_topic` is `max(value)`, the highest
value, not the most recent year's.
1. In `semantics/views/somerville_kpis.view.yml`: rename it `highest_value_for_topic` (same expr, description says highest),
   and add `latest_value_for_topic` as `type: custom`, `sql: "arg_max(value, year)"` (DuckDB), description "Value in the most
   recent year the topic has; group by topic". Check the custom form against how `pct_top_two_box` is written.
2. Read the data first: for 3 topics, compare the new measure with `select topic, year, value ... order by year desc limit 1`.
3. Update `docs/limitations/somerville-at-a-glance-uneven-year-coverage.md` (it describes the old measure) and the overlay in
   `model/semantics.yaml` (label "value in the latest year" for the new one, "highest value for the topic" for the renamed).
4. Run `python3 scripts/build_model.py` (must pass) and `./run.sh` stage 7 so /metrics shows both. Commit, push.

**Reply (Chief, on the app server, 2026-12-21):**
- Done as ordered: `highest_value_for_topic` (max, renamed), `latest_value_for_topic` (`type: custom`,
  `sql: "arg_max(value, year)"`, the same form as `pct_top_two_box`), the limitation and the overlay labels.
  `build_model.py` passes (31 measures, 14 labelled). Stage 7's generator wrote `portal/metrics.html` with both
  (31 measures across 14 views). Copying it to /var/www needs the box: the next `./run.sh` does it.
- **Read the data first: this showed a trap the order didn't foresee.** 21 of 25 topics have a Massachusetts comparator
  row in the same years as Somerville's, so "group by topic" gives either geography. The order's check query
  (`order by year desc limit 1`) has the same problem. Grouped by topic only:
  Median Rent Overtime gives 1,762 (MA) vs Somerville's 2,517, and Median Household Income gives 103,960 (MA) vs
  132,572. Population (Somerville only) is right: 81,036 (2024), where the old max gave 103,908. Grouped by topic and
  geography, all three match the latest row. So the description and the overlay say "group by topic and geography".
- **For Gordon:** keep that, or make the measure Somerville-only
  (`arg_max(value, year) filter (where geography = 'Somerville')`)? The second can't return the state's value by
  mistake, but it hides the comparator.

## 2026-12-21-yb-meetingdocs [OPEN] Agendas, minutes and transcripts for every city board
Gordon 2026-12-21 ("Write both now"). Source `src_meetingdocs`: somervillema.gov/meetingdocs (Council, committees, School
Committee, Planning Board, ZBA and about 20 more boards; agendas, minutes, materials, video links, CART transcripts). No API
found from the cloud (docs/city-inventory.md).
1. From the box, look for a JSON or RSS feed behind the listing before scraping (browser network tab equivalent: fetch the
   listing page and its XHR calls). Check the site's robots.txt and terms; stop and report if they forbid it.
2. dlt load of the listing as `main_bronze.raw_meetingdocs` (one row per document: board, meeting date, type, title, URL);
   documents themselves (PDF, transcript) to S3 `wongway-knowledge/files/civic-pulse/meetingdocs/` only once 1 is clear,
   new or changed files only. Daily, polite rate (one request a second).
3. Start with the City Council and its committees for the last 2 years; widen once that works.
4. Update model/ontology.yaml (new kinds: Board, Meeting, Meeting document; Meeting links to Board and Day) and
   portal/admin/knowledge-map/sources.csv (status loaded), run scripts/build_model.py --rosetta, commit.
Overlaps Legistar (yb-legistar) for the Council: Legistar is the source of truth for matters and votes; this one for
documents and the other boards.

## 2026-12-21-yb-ocpf [OPEN] Campaign finance for councilors (OCPF)
Gordon 2026-12-21 ("Write both now"). Source `src_ocpf`: Massachusetts Office of Campaign and Political Finance, per
councilor (receipts, expenditures, balances by filing).
1. From the box, find OCPF's bulk downloads or report search export for Somerville candidates (city council, mayor). Prefer
   the published bulk data over page scraping. Read the terms.
2. dlt load as `main_bronze.raw_ocpf_filers` and `main_bronze.raw_ocpf_items` (one row per receipt or expenditure), monthly.
3. Contributors are private people: keep names and addresses in bronze only; gold aggregates by councilor, period and
   contributor town/occupation, never by person (rule R6). Ask Gordon before any page shows a donor by name.
4. Update model/ontology.yaml (kinds: Campaign committee, Contribution, Expenditure; Committee belongs to Councilor) and
   sources.csv (status loaded), run scripts/build_model.py --rosetta, commit.

## 2026-12-21-yb-assessor [DOING: built and tested off the box; waits for a session as ubuntu to apply and load] Assessor parcels: the commercial universe for the vacancy report
Yu Bei order for step 1 of `2026-12-20-vacancy` (Universe), written by Chief on the app server 2026-12-21 from what the
source shows; every field below was checked against the data, none guessed.
- **Who / question:** Gordon's vacant-storefronts report (2026-12-20-vacancy): which parcels are ground-floor commercial,
  by ward, before any sign-of-life check. Knowledge map `src_assessor`.
- **Source:** City of Somerville open data `gw4w-w7cw` "FY2025 Tax Parcels" (https://data.somervillema.gov/d/gw4w-w7cw),
  the assessor's data in the MassGIS Level 3 parcel standard: a 4.8 MB zip, `M274_parcels_CY25_FY25_sde.gdb`
  (download `https://data.somervillema.gov/download/gw4w-w7cw/application%2Fzip`). Public, no auth. Licence: public
  record, published on the city's open data portal (the portal states no other terms for this dataset).
- **Freshness:** annual, one file per fiscal year (FY2025 file updated 2025-04-23). Loaded by hand when a new FY appears;
  each load appended and kept (R10); silver reads the newest load per FY. Bronze freshness warn 400 d, error 760 d.
- **Grain and keys:** one row per assessed property (`PROP_ID`; condo units are separate properties) per fiscal year.
  `LOC_ID` (F_<x>_<y>, MA State Plane feet) is the parcel centroid; condo units share it. Use-code lookup M274UC_LUT.
  Geography: centroid point -> ward via dim_ward (all 19,010 valid points fall in a ward).
- **Personal data:** owner name, owner mailing address/city/state/ZIP/country, deed book/page. Bronze only; silver drops
  them (test `assessor_silver_no_owner_columns`). Site addresses stay (properties, not people).
- **Names:** slug `assessor`; bronze `main_bronze.raw_somerville_assessor_parcels_raw` and
  `raw_somerville_assessor_use_codes_raw` (views `raw_somerville_assessor_parcels`, `raw_somerville_assessor_use_codes`);
  silver `stg_assessor_parcels`. Conformed: `dim_ward`.
- **Quirks:** 12 condo-master ids twice (use 995, value 0); `stories` '0' = not recorded; `location` is the unit;
  ZIP mostly blank; city misspelt in 6 rows; sale dates back to 1863; parcel polygons unreadable by DuckDB spatial
  (curved geometry), not needed. Sample: `docs/assessor/sample.csv`.

**Reply (Chief, 2026-12-21, built in a scratch copy; this login can't write ~/civic-pulse or push):**
- Built: `dlt/somerville_assessor_pipeline.py` (download, original to S3 write-once, both layers, row counts checked
  against the geodatabase before and after loading), bronze views + schema (every column described, natural-key test
  at warn, freshness), `stg_assessor_parcels` (7 rules in the header), the project's first dbt unit test
  (`models/silver/unit_tests.yml`), singular tests for grain, no owner columns, bronze-to-silver reconciliation and
  known answers, two evals (a01, a02; silver-only until a gold model exposes it), two limitations entries.
  `dbt_project.yml` gains `on-run-start: LOAD spatial` (unit tests don't run model pre_hooks).
- Test run on a copy of somerville.duckdb taken under the shared warehouse lock (S3 off, `--no-s3`): bronze 19,013 parcel
  rows + 658 use codes, matching the source counts. Silver 19,001 properties: ok 18,986, suspect 12, invalid 3.
  `dbt build` of the three models: PASS 19, WARN 0, ERROR 0; freshness PASS; privacy and known-answer tests PASS;
  `dbt parse` clean; `dim_ward` + `fct_permits` rebuild with the new hook PASS 17.
- **R15 cross-check:** bronze 19,013 rows = 19,001 distinct PROP_IDs = silver 19,001; total assessed value
  $26,083,989,734 in bronze (each id once) and silver. The 12 repeated rows are the gap, each $0.
- **Test cases:** 406 Washington St (The Biscuit) is use 3260 (eating and drinking), 3,318 sq ft, Ward 2: still a
  restaurant parcel to the assessor six years after it closed, which is why step 2 (signs of life) is needed.
  10 Prospect St is use 3420 (medical office), 196,495 sq ft, built 2021, Ward 2.
- **Universe preview** (not yet the vacancy rule): commercial 592 properties on 518 parcel points, mixed use 251,
  industrial 90. Commercial + mixed use by ward: 1:158, 2:211, 3:116, 4:75, 5:84, 6:138, 7:61.
- **To apply (as ubuntu, between runs):**
  ```
  cd ~/civic-pulse && git am /path/to/patches/*.patch
  .venv/bin/python dlt/somerville_assessor_pipeline.py
  cd dbt && ../.venv/bin/dbt build --select raw_somerville_assessor_parcels+ raw_somerville_assessor_use_codes+ assessor_silver_no_owner_columns
  ```
  run.sh builds bronze and gold only, so silver is built by that command (annual source; not wired into run.sh).
- **For Gordon:** (1) which codes make the "ground-floor commercial" universe: proposed all 3xxx except parking lots
  (3370), land (39xx) and utilities, plus 0xxx mixed use (shops with flats above), and no 4xxx industrial; (2) the
  file has no floor-of-use, so "ground floor" is inferred from use code and building type, confirm that's acceptable.
