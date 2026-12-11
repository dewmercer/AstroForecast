# Observing log

Decided by Claude while Dave was away (2026-12-10); feature 5 of the list Dave picked. Dave chose "synced with
iCloud".

**Intent.** Record each session (where, what was seen, how the sky really was) next to what the app forecast, so
the forecasts can be judged and remembered nights found again.

**Design.**
- Kit (`Log/ObservingLog.swift`, Foundation only, for Windows to reuse): `LogEntry` with date, place name and id,
  the night's forecast ratings, the observer's own seeing and transparency (1–5, optional), targets, notes and a
  modification date. Only id, date, place name and modification date are required, so other versions' entries
  read. `ObservingLog.merged` keeps the later edit of each entry.
- Sync: iCloud's key-value store (`NSUbiquitousKeyValueStore`), one key per entry ("log.<id>", JSON). Chosen over
  CloudKit: it needs no container registered in the developer portal and no schema deployed by hand, and it works
  with automatic signing, so it could be set up and verified unattended. The iPhone, iPad and Mac apps share one
  store (same bundle id). Limits: 1 MB and 1,024 keys in all, so about a thousand entries of ordinary length. If
  the log outgrows that, move to CloudKit (the per-entry format carries over).
- The local file (`observing-log.json` in Application Support) is the source the UI reads. At launch the file and
  iCloud are merged both ways. Other devices' changes arrive by notification: a newer copy replaces ours, a
  removed key deletes. Known gap: with no tombstones, an entry deleted on one device while another is offline
  comes back when that device next launches.
- UI: a book button (iPhone toolbar, iPad sidebar header, Mac toolbar) opens the log: entries newest first, each
  with date, place, the sky as seen and as forecast, and targets. "+" starts an entry from the night on screen
  (its dark-hours start, place and forecast). Tap to edit; swipe or context menu to delete.
- Not on the watch. Windows keeps its own local log (Windows batch).
