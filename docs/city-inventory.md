# Inventory: everything Somerville publishes, ranked for councilor pages

ORDERS `2026-12-21-inv-city`. Built 2026-12-21 from a cloud session: web research plus the May 2026 Socrata catalog
(`docs/socrata-inventory.md`). The table is `city-inventory.csv` next to this file (37 sources). Its ids match
`portal/admin/knowledge-map/sources.csv`; the 13 new ones were added there too.

Scores: `use_for_councilor_pages` 1-5 (5 = a councilor page is thin without it); `cost_to_add` 1-5 (1 = loaded or a
plain SODA pull, 5 = scraping, paid or licensed). `history_from` marked "check" was not verified: confirm it in the
source's own order.

## Top 10 (high use, low cost)

| # | Source | Use | Cost | Becomes |
|---|---|---|---|---|
| 1 | Ward boundaries + councilor-to-ward | 5 | 1 | loaded; the hand-made councilor table stays in `yb-council` |
| 2 | Legistar (matters, sponsors, votes, minutes) | 5 | 2 | `yb-legistar` (open; test the API from the box) |
| 3 | 311 by ward | 4 | 1 | loaded |
| 4 | Agendas, Minutes & More (all boards) | 5 | 3 | new `yb-meetingdocs` (no API seen: listing scrape, PDFs to S3) |
| 5 | Councilor newsletters | 5 | 3 | `yb-newsletters` (open) |
| 6 | OpenTowns summaries and transcripts | 4 | 2 | none yet: ask OpenTowns first; then `yb-opentowns` |
| 7 | Permits and licenses (nneb-s3f7) | 4 | 2 | `yb-permits` (blocked) |
| 8 | City budget book | 4 | 3 | `yb-budget` (open) |
| 9 | Police dispatch calls (CAD) | 3 | 2 | CP-16 (first new sources) |
| 10 | Campaign finance (OCPF) | 3 | 2 | new `yb-ocpf` |

Next after these: crashes (CP-16), Capital Investment Plan, city news, participatory budgeting.

## Name clash

The name CivicPulse is used by an unrelated volunteer project, now called OpenTowns. It publishes AI summaries and full
transcripts of Somerville City Council and Finance Committee meetings at civic-pulse.github.io/somerville-ma (seen from
May 2025), plus a podcast feed. It says its summaries contain mistakes and links each one to the official recording. For
us it is a likely collaborator and a possible transcript source (it would save the cost of transcribing Granicus video
ourselves), not a record to republish. Ask before reusing anything.

## Findings

- The city's meeting listing (somervillema.gov/meetingdocs) covers the Council and its committees, the School
  Committee, Planning Board, ZBA and about 20 more boards, with agendas, minutes, materials, video and CART transcripts
  as document types. It filters by title, type, department and date but has no API that we found.
- Several Socrata tables have stopped: old permits (2023-05), parking permits (2020-12), website analytics (2023-05),
  the old CIP table (2016). Leave them out unless a question needs history.
- Budget and CIP live in ClearGov web books with PDF export (FY27 passed June 25 2026, about $394 million; school
  budget about $122.5 million). Tables have to be pulled out of the book: see `yb-budget`.
- Assessor, Google Places, Street View and LoopNet are for the vacancy report, not councilor pages. Places and Street
  View are paid; LoopNet's terms forbid scraping, so check them before any order.
