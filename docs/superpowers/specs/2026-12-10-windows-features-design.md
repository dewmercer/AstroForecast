# Windows: best night, what's up, light pollution, log and share

The Windows app gets the five features the Apple apps gained on 2026-12-10, ported after them ("Apple first,
Windows after"). Decisions made while the owner was away are marked as my call.

## Engine (AstroForecast.Core)

- `Sky/`: planets, lunar eclipses, meteor showers and `SkyTonight.Compute`, ported line for line from the Kit, with
  the Kit's spot checks as tests.
- `NotificationDecider.BestNight` and `NotificationRule.BestNightOfWeek` (off by default, so older settings files
  read as before). `NotificationDecision` carries the evening date.
- Light pollution was already ported with the Kit change (the parity case `london-bortle7`).
- `Log/ObservingLog.cs`: the same JSON as the Apple log, so entries could move between platforms later.

## App

- **Best night:** a toggle under the evening alert. The evening check shows tonight's alert and, when it fires, the
  week's best night ("Best night this week", "Sat 12 Dec · Deep sky: Excellent 22:00–04:00 · Home"); each is
  recorded so it is sent once.
- **What's up:** a section under the hourly grid's legend in the night detail.
- **Light pollution:** a light bulb button on each saved place opens a menu of Not set and Bortle 1–9; the row shows
  "Bortle N", and the forecast on screen is rebuilt (not refetched) when it changes.
- **Observing log:** a title-bar button opens the log; "New entry" starts from the night on screen. My call: the log
  is kept on the PC only (`observing-log.json` in `%LOCALAPPDATA%\AstroForecast`). iCloud has no supported Windows
  API, and a second sync service is out of scope.
- **Share:** my call: a copy button beside the night's title copies the forecast as text (the Apple text share, same
  wording). An image share was left out: Windows sharing to other apps needs a packaged app, and pasting text into
  chat or email covers the common case.

## Not done

- Moving log entries between the PC and Apple devices (an export/import would do it; the formats already match).
