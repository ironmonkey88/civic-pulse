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
