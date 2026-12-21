---
id: legistar-coverage-and-refresh
title: Legistar is loaded from 2020; votes only where an item has a pass/fail flag; recent events re-read every run
severity: warning
affects:
  - main_silver.stg_legistar_matters
  - main_silver.stg_legistar_events
  - main_silver.stg_legistar_votes
  - main_silver.stg_legistar_sponsors
since: 2026-12-21
status: active
---

# Legistar coverage and refresh

- **History.** The API holds matters back to 2009-11-12 and events back to 2010-01-04. The first load starts at
  `LEGISTAR_SINCE` (default 2020-01-01); later runs are incremental on the last-modified time. A load from 2009 is
  possible (same pipeline, earlier date) but takes hours of polite requests. `dim_date` is built from 311's range,
  so events before that range would fail the warn-level date relationship.
- **Votes.** Read per agenda item, and only for items with a pass/fail flag. A voice vote with no roll call has no
  vote rows: the item's result is there, but not who voted how.
- **Refresh.** An event's last-modified time doesn't move when its votes are entered, so every run re-reads the
  items and votes of every event from 60 days back to 14 days ahead. A vote changed more than 60 days after the
  meeting is missed until a full re-read.
- **Children through parents.** The API refuses the top-level /eventitems, /votes and /mattersponsors lists, so
  sponsors, items and votes cost one request per matter, event or item.
- **Matters from before the load window.** Votes in the window can be on matters introduced before 2020. Their
  `matter_id` doesn't resolve to `stg_legistar_matters` (warn-level relationship).
- **Agendas, minutes and video** are links only in this order.
