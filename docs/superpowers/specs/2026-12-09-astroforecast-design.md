# AstroForecast — Design

Date: 2026-12-09
Status: Draft, awaiting approval (builder check done)

## 1. Intent

AstroForecast tells a home astronomer whether it's worth setting up tonight, and which hours are best, for planetary and for deep-sky observing. It forecasts clouds, transparency, darkness, and astronomical **seeing**, meaning atmospheric steadiness, driven mainly by jet-stream and upper-air wind shear and by temperature structure.

It starts as the author's personal tool. It may later be published free on the App Store. All code is open source under the MIT license, with no ads, no accounts and no analytics.

The main question is "is tonight worth setting up?" The second is "if I get up early, which hours are good?"

## 2. Goals

- A per-night forecast for **up to 7 nights** at the current location, plus any saved place.
- **Two separate scores per night and per hour**: **Planetary** (driven by seeing) and **Deep sky** (driven by clouds, transparency and darkness), because the same night can be good for one and bad for the other.
- An **hourly breakdown from dusk to dawn** for any night, so a good pre-dawn window is visible even when the evening is poor.
- A **"best window"** for each night: the best contiguous run of hours.
- **Dew risk** indication.
- **Places**: the current location (GPS) plus a saved list. Places are added by name search (city, town, postal code where the geocoder supports it) or by entering latitude/longitude.
- **Optional notifications** ("Clear and steady tonight"), **off by default**, which the user can turn on or off.
- **Localized** into English (base), French, German, Dutch, Brazilian Portuguese and Spanish.
- Built so that **watchOS and macOS** can reuse the core unchanged, and a **Windows** version later can port or compile the core without untangling it from UI code.

## 3. Non-goals (v1)

- **App Store release work** (privacy manifest, localized screenshots, store listing). v1 is iPhone-first for the author's own use. It runs on iPad as a scaled iPhone app, with no iPad-specific layout. *(Author's-delegate call.)*
- watchOS, macOS and Windows apps (the structure supports them; they aren't built in v1).
- Home-screen widgets.
- Any backend server, user accounts, sync or analytics.
- Light-pollution / Bortle maps, target or object recommendations, observing logs.
- Forecasts beyond 7 nights.

## 4. Anti-goals (failure even if it "works")

- **False precision.** Seeing is a heuristic forecast. The UI must not present it as more accurate than it is, and confidence must visibly drop for nights 4–7.
- **Hammering Open-Meteo.** Exceeding the free, non-commercial usage terms would break the app for everyone. Fetches are cached and bounded.
- **A black-box seeing number.** The algorithm must be documented in the repo and unit tested, so others can inspect and improve it.
- **Mixed-up time zones.** A saved place in another time zone must show nights and hours in *that place's* local time, labeled clearly.

## 5. Constraints

- iOS 17+, Swift, SwiftUI.
- **Data from Open-Meteo only** (forecast, air-quality and geocoding APIs), called directly from the device. This is allowed under Open-Meteo's free non-commercial terms because the app is free, open source and ad-free. The free limit is ~10,000 calls/day per client IP. Open-Meteo data is CC BY 4.0, so **attribution must appear in the app** (About screen).
- No server of our own.
- Every dependency must be license-compatible with MIT.

## 6. Approaches considered

| | Approach | Trade-off | Outcome |
|---|---|---|---|
| **A** | Native SwiftUI apps over a shared, UI-free Swift package that holds all fetching, scoring and astronomy | Best watchOS, notification and widget support; no server; no running costs. Windows needs its own UI later, and Swift-on-Windows for the core is a likely but unproven path. | **Chosen** |
| B | Cross-platform UI framework (Flutter / .NET MAUI) | One UI for iOS, macOS and Windows, but no watchOS support, and widgets and background tasks still need native code, so it ends up as two stacks anyway. | Rejected |
| C | Small server computes forecasts; thin clients on each platform | Easy Windows support and exactly-timed push notifications, but needs hosting and maintenance, and routes all users through one IP, which breaks Open-Meteo's free limits. Wrong for a free personal tool. | Rejected |

The author chose **A**. Accepted consequence: iOS background refresh timing is opportunistic, so the evening notification arrives approximately, not at an exact time, and may be skipped if the app hasn't been used recently.

## 7. Architecture

```
AstroForecast (Xcode project)
├── AstroForecast (iOS app target, SwiftUI)
│     screens, view models, location permission, notifications,
│     background refresh, String Catalogs
└── AstroForecastKit (local Swift package; Foundation only, no UIKit/SwiftUI/CoreLocation)
      ├── OpenMeteo     – request building, decoding, caching policy
      ├── Astronomy     – sun/moon positions, twilight, moon phase/illumination, rise/set
      ├── Seeing        – seeing, transparency, dew, and the two scores
      └── Forecast      – assembles "nights" and "hours" for a place, best window
```

Rules:
- **AstroForecastKit must not import Apple UI or platform frameworks** (UIKit, SwiftUI, CoreLocation, UserNotifications, BackgroundTasks). Foundation only, plus `FoundationNetworking` where needed on non-Apple platforms. This keeps it portable to watchOS, macOS and, later, Windows/Linux.
- All scoring and astronomy are **pure functions** of decoded inputs, so they're deterministic and unit-testable with recorded JSON fixtures.
- The app target owns platform concerns: location, persistence location, notifications, background tasks and UI.

## 8. Data

### 8.1 Forecast (Open-Meteo `/v1/forecast`)
One request per place, `timezone=auto`, `forecast_days=8` (to cover the 7th night through dawn), hourly:

- Surface: `temperature_2m`, `dew_point_2m`, `relative_humidity_2m`, `wind_speed_10m`, `wind_gusts_10m`, `visibility`
- Clouds: `cloud_cover`, `cloud_cover_low`, `cloud_cover_mid`, `cloud_cover_high`
- Pressure levels (at least 1000, 925, 850, 700, 500, 300, 250, 200 hPa): `wind_speed_*`, `wind_direction_*`, `temperature_*`, `relative_humidity_*`, `geopotential_height_*`

Model: Open-Meteo's default `best_match` unless testing shows a specific model gives better pressure-level coverage (builder's call).

### 8.2 Air quality (Open-Meteo `/v1/air-quality`)
`aerosol_optical_depth` (and `dust` if useful) for transparency. This forecast covers fewer days than the weather forecast. Beyond its range, transparency is computed without aerosols and confidence is lowered.

### 8.3 Geocoding (Open-Meteo geocoding `/v1/search`)
Place-name search, passing the device language so results come back localized. Lat/long entry accepts decimal degrees and degrees-minutes-seconds. A place entered by coordinates gets a name from the user (prefilled with the coordinates).

### 8.4 Caching and request budget
- Cache the last forecast per place on disk with its fetch time.
- Refetch only when the cache is older than **1 hour** (models update every few hours, so this is ample), or on explicit pull-to-refresh, with a minimum of 10 minutes between manual refetches.
- When offline, show the cached forecast with its age clearly labeled.

## 9. Forecast logic

### 9.1 Nights
- A **night** is the 24-hour block from local noon on date D to local noon on D+1, in the place's time zone, labeled by the evening date D. The display trims it to sunset → sunrise. Using noon-to-noon means night assembly never depends on a sunset or sunrise existing. *(Builder-check resolution, author's-delegate call.)*
- Darkness phases come from sun altitude: civil (−6°), nautical (−12°), astronomical (−18°). "Dark" means astronomical night. When there's no astronomical night, the app says so and uses nautical darkness. When there's no nautical darkness either (high-latitude summer, midnight sun), the night card says "No darkness tonight", the deep-sky score is Bad, and the planetary score is still shown (bright planets can be observed in twilight). Under polar night, the dark hours are simply all hours with the sun below −18°, trimmed to the noon-to-noon block.
- Moon: altitude, phase/illumination, rise and set per hour, all computed on device in `Astronomy` (Meeus-style algorithms, or an MIT-compatible package; builder's call, validated against published ephemerides in tests).

### 9.2 Seeing (hourly, 1–5)
A documented heuristic, versioned in `docs/seeing-algorithm.md`, based on established methods (layered wind shear and thermal stability, as used by existing seeing forecasts):

- **Upper-air turbulence:** jet-level wind speed (250/200 hPa) and wind **shear between adjacent pressure layers** (strongest contributor).
- **Stability:** temperature lapse rate between layers; stable layering with strong shear produces turbulence.
- **Boundary layer:** surface wind and gusts, and the surface temperature trend in the early evening (ground cooling causes local turbulence).
- Output is a 1–5 integer (5 = excellent), with an indicative arcsecond band shown only in the detail view.

The exact formula and coefficients are left to the builder. They must be documented, unit tested, and easy to recalibrate. A future goal (not v1) is to let the author log actual conditions to tune them.

**v1 validation bar (author's decision): plausibility only.** Tests confirm sensible behavior (more jet-stream wind or shear never improves seeing, calm stable conditions score well, and so on). The builder spot-checks a handful of real nights against Meteoblue's and 7Timer!'s seeing forecasts and records the comparison in `docs/seeing-algorithm.md`. No formal comparison harness or data-collection period in v1. The author tunes it over time from real observing.

### 9.3 Transparency (hourly, 1–5)
Based on mid- and upper-level humidity (850/700/500 hPa RH), high (thin) cloud, aerosol optical depth, and visibility.

### 9.4 Dew risk (hourly flag)
Flagged when the temperature-to-dew-point spread is ≤ ~2–3 °C with light wind. The threshold is the builder's call, documented.

### 9.5 Scores (hourly, and per night)
- **Clouds gate both scores:** heavy total cloud caps a score at "Poor" or lower regardless of other factors.
- **Planetary score** = mainly seeing, gated by cloud, with a small transparency component.
- **Deep-sky score** = cloud, transparency and darkness. Darkness accounts for twilight phase and moonlight (moon above the horizon × illumination). A bright moon caps the score.
- Both are 1–5 with labels: Bad / Poor / Fair / Good / Excellent.
- **Per-night score** = based on the best window, not the dusk-to-dawn average, so a great 2–5 a.m. stretch isn't hidden by a cloudy evening. The night card shows both the best-window score and the window's times.
- **Best window** = the longest contiguous run of hours at or near the night's peak score (≥ 2 hours preferred), computed separately for each score.
- **Confidence:** nights 1–3 normal; nights 4–7 shown visibly as lower confidence (for example faded styling plus a "low confidence" label). Seeing confidence drops faster than cloud confidence.

## 10. App (iOS)

### 10.1 Main screen: "is tonight worth it?"
```
 Home ▾                          📍
 ─────────────────────────────────
 TONIGHT  Tue 9 Dec   dark 18:02–05:41
   Planetary  ●●●●○  Good
   Deep sky   ●●○○○  Poor — Moon 78%, haze
   Best window: 01:00–04:00
 ─────────────────────────────────
 Wed   Planetary ●●○○○  Deep sky ●●●●○
 Thu   Planetary ●○○○○  Deep sky ●○○○○  ☁
 Fri … (up to 7 nights, lower-confidence nights faded)
```
- The place picker sits at the top (current location and saved places). The 📍 button jumps to the current location.
- Each night has a one-line reason for its scores (biggest limiting factor: "Moon 78%", "jet stream 55 m/s", "high cloud").
- Times are in the place's local time. If that differs from the device time zone, the time zone is shown.

### 10.2 Night detail: hourly, dusk to dawn
```
        18  19  20 … 02  03  04  05
 Cloud  ░░  ░░  ▒▒    ░░  ░░  ░░  ▒▒
 Seeing  2   2   3     4   4   4   3   (1–5)
 Transp  3   3   2     3   3   3   2
 Jet    48  52  55    41  38  35  33  m/s
 Moon   ▲ up ……………… set 01:12
 Dew risk           ⚠ 03:00+
```
- Rows: both scores, total and layered cloud, seeing, transparency, jet-stream speed, surface wind, temperature/dew point, moon altitude and illumination, twilight shading, dew-risk marks.
- It scrolls horizontally, with the best window highlighted.

### 10.3 Places
- Current location uses "When In Use" location permission. If permission is denied, the app works with saved places only and explains how to enable location.
- Saved places: add by search or by coordinates, then rename, reorder or delete. Stored on device in the app's own container (Codable file, or SwiftData if the builder prefers). **No App Group in v1**: App Groups require a paid developer account, and nothing in v1 shares data with another target. Moving the data to an App Group is part of the later watch/widget work. *(Author's-delegate call.)*
- **Last known location:** each time the app gets a location fix while open, it saves it (rounded to ~1 km) as the "current location" place. Background work uses this saved location. The app never asks for "Always" location permission.

### 10.4 Settings
- Units: follow locale by default, with an override (°C/°F, m/s, km/h, mph, knots).
- Notifications (see 10.5).
- About: version, MIT license, source link, **Open-Meteo attribution (CC BY 4.0)**, and a short plain-language explanation of how scores are calculated, including the "this is a forecast heuristic" caveat.

### 10.5 Notifications
- **Off by default.** Turning on requests notification permission.
- Options: which place (current location or one saved place), which score triggers it (Planetary, Deep sky, or either), and a threshold (default "Good" or better).
- Target time: late afternoon (default ~16:00 in the **device's** time zone, user-adjustable).
- **Trigger rule:** tonight's best window for the chosen score reaches the threshold **and lasts at least 2 hours**, wherever it falls between dusk and dawn. The notification states the score, the window and the place, so a pre-dawn window isn't mistaken for an evening one, e.g. "Planetary: Good 01:00–04:00 · Home". When the place is "current location", the notification uses the last known location and names it.
- Mechanism: a `BGAppRefreshTask` fetches and scores, then schedules a local notification if the trigger rule is met. At most one notification per night per place. The app makes no promise of exact delivery time. The settings screen says so plainly.
*(Trigger rule, time zone and location source are author's-delegate calls from the builder check.)*

### 10.6 Localization
- String Catalogs (`.xcstrings`), English base, plus `fr`, `de`, `nl`, `pt-BR`, `es`. Portuguese is **Brazilian** (author's decision). No `pt-PT` in v1.
- Dates, times, numbers and units go through Foundation formatters, never string-built.
- Geocoding results are requested in the device language.
- Initial translations may be machine-drafted and marked for review. The author will review them over time.

## 11. Testing

- `AstroForecastKit` has unit tests with **recorded Open-Meteo JSON fixtures**: decoding, night assembly across time zones and DST changes, high-latitude no-dark nights, seeing/transparency/score outputs for known situations, best-window selection.
- Astronomy tests are checked against published sun/moon rise-set, twilight and illumination values for known dates and locations.
- App-level tests are limited to view-model logic. UI is checked manually or with previews.

## 12. Left to the builder

- The exact seeing, transparency and score formulas and coefficients (documented and tested, per 9.2–9.5).
- Astronomy implementation (own Meeus code vs an MIT-compatible package).
- Persistence mechanism (Codable file vs SwiftData), Open-Meteo model choice, cache file layout.
- Visual styling, colors (including a red night-vision mode if cheap; optional), app icon.
- Folder and module naming inside the package.
