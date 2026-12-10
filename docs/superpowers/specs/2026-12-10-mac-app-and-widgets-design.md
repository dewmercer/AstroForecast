# AstroForecast for Mac, plus widgets: design

Date: 2026-12-10. Status: draft (builder-checked), awaiting approval.

## Intent

The user wants AstroForecast on their Apple silicon Mac in two forms:

- a window to open when deciding about tonight;
- a widget to glance at.

They also want the same widget on the iPhone and iPad, on both the Home Screen and the Lock Screen. The question the app answers stays the same: "is it worth setting up tonight?"

## Goals

- **Native Mac app.** It shows the same forecast as iOS: the same scores, places and settings. Apple silicon only (arm64), macOS 14+.
- **Mac window.** It works like the iPad split view: the nights list beside the night detail with the full hourly grid. It is resizable, and has Mac menus, keyboard shortcuts and a standard Settings window (⌘,).
- **Widgets** on iPhone and iPad (Home Screen small and medium; Lock Screen rectangular, circular and inline) and on Mac (desktop and Notification Center, small and medium). They show tonight's verdict for a chosen place.
- **One codebase.** Shared code stays shared. The Kit stays Foundation-only.

## Non-goals (this round)

- The evening alert on Mac. The widget covers the at-a-glance need there, and the Mac Settings window hides the alert section. Can be added later.
- iCloud sync of places and settings between devices. Each device keeps its own.
- The Apple Watch and Windows apps. They are queued separately. The widget code is written so watchOS complications can reuse it later.
- Intel Macs. The user chose Apple silicon only.

## Anti-goals

- A Mac app that feels like an iPad app in a window. That means no touch-sized controls, no sheets where Mac uses windows, and no missing menus.
- A widget that shows stale data as if it were current. Every widget shows when its forecast was made.
- New data leaving the device. Widgets use the same rounded coordinates (about 1 km) and the same Open-Meteo requests as the app.

## Approaches considered

| | Approach | Trade-off | Decision |
|---|---|---|---|
| A | Native SwiftUI Mac app sharing the iOS app's code (multiplatform target), plus a WidgetKit extension for iOS and macOS | Real Mac feel and one codebase. Mac polish (menus, window sizing, hover) is hand work. | **Chosen by the user** |
| B | Mac Catalyst | Less work, but looks and behaves like iPad. The widget is still separate work. | Rejected |
| C | "Designed for iPad" on Mac | Almost no work, but not a Mac app and no widget of its own. | Rejected |

## Design

### Structure

- **AstroForecastKit** is unchanged in role.
  - New: a small `TonightSummary` model and builder (described under Widgets) that widgets and the app both use.
  - It must keep building for macOS, which it already does (`swift test` runs on macOS).
- **App target:** one multiplatform app (iOS and macOS destinations) with the bundle id `org.davemercer.astroforecast`. That allows universal purchase later.
  - Platform differences use `#if os(macOS)` or small platform-specific files, never duplicated screens.
  - The Mac build is `ARCHS = arm64` with a deployment target of macOS 14.0.
- **Widget extension:** `AstroForecastWidgets` (iOS and macOS), bundle id `org.davemercer.astroforecast.widgets`.
- **Shared container:** an App Group, `group.org.davemercer.astroforecast`. Places (`places.json`), settings and the forecast cache move to the group container so the app and the widget read the same data.
  - **One-time migration:** on first launch after the update, move existing files from the app's own container, so the user keeps their places.

### Mac app

- **Window:** a `WindowGroup` showing the existing split view: the nights list sidebar beside the night detail.
  - Minimum window size: the full hourly grid fits without scrolling, about 900×600 pt.
  - The sidebar header (place menu, location, refresh) moves into the window toolbar.
- **Settings:** a `Settings` scene, opened with ⌘,. It reuses the existing settings content in Mac form style, minus the evening alert section. About is a tab or section in it.
- **Menus:**
  - File: New Place… ⌘N, which opens the add-place window or sheet.
  - View: Refresh ⌘R.
  - The standard About menu item opens the About content.
- **Places management:** a sheet sized for Mac, with Mac-style list editing (delete key, drag to reorder) and rename via double-click or the context menu.
- **Location:** CoreLocation "when in use" (Wi-Fi based on Mac), with the same rounding. If permission is denied, the app works with saved places only.
- **Look:** dark-first like iOS. Rows and buttons sized for a pointer, with hover highlights on night rows. The hourly grid stretches to the window width, using the existing 64 pt column cap.
- **Icon:** the existing icon in the macOS format. macOS draws its own rounded shape and shadow. A Mac-specific render goes in `design/icon/`.

### Widgets

- **Content source:** a `TonightSummary` for one place:
  - tonight's planetary and deep-sky ratings and limiting factors;
  - the best windows (with the "1 h only" flag);
  - the dark interval;
  - the Moon line;
  - the next two nights' ratings;
  - the place name;
  - the forecast's issue time.
- **Configuration** (an App Intent):
  - Choose the place. The default, "Same as app", follows the app's selected place; otherwise pick any saved place. "Current location" uses the app's last saved rounded location, so the widget never asks for location permission itself.
  - Choose the score. Both is the default; Planetary or Deep sky are the alternatives. This only matters for the circular Lock Screen size.
- **Families:**
  - **Home and desktop small:** the place, "Tonight", and two rows of dots (Planetary, Deep sky) with a one-word rating.
  - **Home and desktop medium:** the small content plus each score's best window and reason, and a strip with the next two nights' dots.
  - **Lock Screen rectangular:** "Tonight · Planetary ●●●○○ · Deep sky ●○○○○" plus the best window. Monochrome-friendly.
  - **Lock Screen circular:** the chosen score as a 1–5 gauge.
  - **Lock Screen inline:** "Tonight: Good / Poor" (planetary / deep sky).
- **Staleness:** every family except inline shows "as of 16:05" (fetch time) in small text; see decision 3.
- **Refresh:**
  - The timeline provider uses the Kit client with the shared cache: refetch if the cache is older than 1 hour, otherwise reuse it.
  - The timeline has an entry now, an entry at dusk (when "Tonight" content may change emphasis), and an entry at local noon, when "tonight" rolls over to the next night.
  - Reload policy: after the next entry.
  - The app calls `WidgetCenter.reloadAllTimelines()` after it refreshes or when places or settings change. The Moon setting, units and time display affect what the widget shows.
- **Tap:** opens the app on that place and night with a URL such as `astroforecast://night?place=<uuid>&date=yyyy-MM-dd`.
- **Units, time display and Ignore the Moon:** these follow the app's settings through the shared container.
- **Localization:** all widget strings go in a widget String Catalog, in the same 6 languages (machine draft, needs_review). The localization checker covers it.

### Privacy

- There are no new kinds of data and no new destinations. Widgets make the same Open-Meteo requests with the same rounded coordinates. The App Group container stays on the device.
- PRIVACY.md gains one sentence: widgets fetch the same forecast in the background. The App Store privacy answers don't change.

### Testing

- **Kit:** tests for `TonightSummary` (night choice at noon rollover, staleness flag, one-hour flag, next nights). They run on macOS.
- **App:**
  - The existing iOS tests keep passing.
  - A macOS test run of the same suite (`-destination 'platform=macOS'`) where tests aren't iOS-specific.
  - Migration test: files move from the old container to the group container exactly once and nothing is lost.
- **Widget:**
  - Timeline provider tests: entry dates (now, dusk, noon), and stale cache vs fresh cache, using an injected clock and a fake client.
  - Snapshot screenshots of each family in English and one long language (es), for review.
- **Manual:**
  - Install on the user's iPhone and iPad and add each widget.
  - Run the Mac app on the user's Mac and add the desktop widget.

### Rollout and documentation

- **README:** Mac and widget screenshots, kept current per the CLAUDE.md rule. Add a Mac window shot and a widgets shot.
- **CLAUDE.md:** Mac build and test commands, the App Group, and the widget target.

## Left to the builder

- Exact widget layouts and type sizes, within the content above.
- Whether Places on Mac is a sheet or a separate window.
- How to structure `#if os` splits, following the existing file layout.
- The XcodeGen specifics for a multiplatform target and an extension.

## Decisions from the builder check (my calls, reviewable)

1. **Selected place is saved.**
   - `selectedPlaceID` is persisted in the shared settings.
   - The app restores the last viewed place on launch. Today it always starts on the current location or the first place.
   - "Same as app" in the widget follows this saved selection.
   - The Mac app is a single main window (a `Window` scene, not multiple windows), so there is exactly one selection.
2. **Settings move to a shared `UserDefaults(suiteName:)`.**
   - All AppSettings keys move, alert keys included, so there's one store.
   - The migration copies every key across once, guarded by a `migratedToAppGroup` flag. The same flag guards moving `places.json`.
   - The forecast cache is not migrated. It is dropped and refetched.
   - If the widget runs before the app has migrated (empty container), it shows "Open AstroForecast to set up".
3. **Widget refresh.**
   - Timeline reload points:
     - hourly from 2 hours before dusk until dawn;
     - every 3 hours during the day;
     - plus local noon, when "tonight" rolls over.
   - Each reload refetches only if the shared cache is older than 1 hour. That's about 20 reloads a day, well inside WidgetKit's budget.
   - "As of 16:05" means the fetch time (`fetchedAt`). Open-Meteo's model run time isn't decoded and isn't needed.
   - If a fetch fails and the cached forecast is older than 6 hours, the widget dims and says "Can't update", rather than "Update in app".
4. **Shared display code and strings.**
   - Night assembly moves from `ForecastViewModel` into the Kit (`NightAssembly`). `TonightSummary` reuses the app's rule for "tonight": the first night with dark hours. So the widget and app always agree.
   - The display helpers are compiled into both the app and the widget, with **one** String Catalog shared by both targets, so the wording is identical. The helpers are `LimitingFactorText`, `MoonText`, rating labels and `Formatters`. There is no separate widget catalog.
   - The widget reads settings through a small read-only `SharedSettingsReader`. It has no `@MainActor` dependency, no notification center and no side effects.
5. **App Group IDs differ by platform.**
   - iOS: `group.org.davemercer.astroforecast`.
   - macOS: the team-prefixed `439DFSB44F.org.davemercer.astroforecast`, which avoids macOS 15's cross-app data prompt.
   - One `AppGroup.identifier` helper chooses between them with `#if os`.
6. **Widget place choices.** "Same as app" (the default), "Current location", or any saved place.
   - If Current location has no saved fix yet, the widget falls back to the first saved place. With no places at all, it shows "Open AstroForecast to choose a place".
   - If the chosen place has been deleted, the widget falls back to "Same as app".
7. **Mac-specific code.**
   - Wrapped in `#if os(iOS)`: `BackgroundRefresh` and all its callers. That covers `AppModel.alertRuleChanged` and `scoringOptionsChanged`, the scene-phase scheduling, and the iOS-only test suites.
   - Mac substitutes:
     - `x-apple.systempreferences:` for the Location Services link;
     - toolbar placements;
     - `.listStyle(.sidebar)` or `.inset`;
     - no `navigationBarTitleDisplayMode`, `EditButton`, `swipeActions` or `textInputAutocapitalization`;
     - ⌘R for refresh, because `.refreshable` does nothing on macOS.
   - `AppModel` is injected into both the main window and the `Settings` scene.
8. **Deep link.** `astroforecast://night?place=<uuid>&date=yyyy-MM-dd`.
   - The date is interpreted in the place's own time zone, matching `NightForecast.id`, which is noon local.
   - Handled with `onOpenURL` on both platforms, and registered via `CFBundleURLTypes`.
9. **Project.**
   - `project.yml` gets per-SDK settings: `ARCHS[sdk=macosx*] = arm64`, the macOS 14 deployment target, and Info.plist keys split by platform.
   - The Mac app has sandbox entitlements (network client, location), and both the app and the widget get the App Group.
   - The test target becomes multiplatform. Its iOS-only suites are guarded.
   - The scheme includes the widget.
