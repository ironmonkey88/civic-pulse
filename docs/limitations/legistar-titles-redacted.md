---
id: legistar-titles-redacted
title: Matter titles that name residents are removed in silver; the matter type stays
severity: info
affects:
  - main_silver.stg_legistar_matters
since: 2026-12-21
status: active
---

# Matter titles that name residents are removed in silver; the matter type stays

Legistar titles of some matter types name private residents: licence holders and applicants, people writing public
communications or organising public events, grants of location, citations and remembrances, and appointees or
claimants in Mayor's requests. `stg_legistar_matters` sets `matter_title` to null for those
(`title_redacted`, `redaction_reason`). It keeps the type, status, dates and file number, so counts by type and by
councilor still work. The rule is by type plus a pattern (appoint, reappoint, claim, abutter); a resident named in
an Order or Resolution title isn't caught by it. Free-text fields (MatterName, notes, MatterText*, MatterEXText*) are
not carried to silver at all. The singular test `legistar_no_resident_titles` fails the build if a title of a redacted
type survives. Bronze keeps the titles as published (R9).
