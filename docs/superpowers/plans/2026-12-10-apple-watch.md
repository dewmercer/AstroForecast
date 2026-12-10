# AstroForecast Apple Watch Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship an Apple Watch app with watch-face complications that runs on the user's Apple Watch Series 4. It shows the same scores as the phone, for places and settings synced from the iPhone.

**Architecture:**
- A watchOS 10 SwiftUI app is embedded in the iOS app as its companion.
- The iPhone pushes a small snapshot to the watch over WatchConnectivity: places, the selected place, and the display and scoring settings.
- The watch fetches and scores the forecast itself with AstroForecastKit, and caches it in its own App Group.
- A watchOS WidgetKit extension provides complications. It reuses the widget content logic.

**Tech Stack:** Swift 6, SwiftUI, WatchConnectivity, WidgetKit (watchOS accessory families), Swift Testing, XcodeGen, Xcode 27.2.

**Spec:** none written. The user chose "just dive in" on 2026-12-10, so the design decisions are recorded below and in Global Constraints.

## Design decisions (controller's calls, user opted out of questions)

- **Who it's for:** a glance on the wrist, outdoors at the telescope, when the user doesn't want to take out the phone.
  - The app shows tonight first.
  - Then the next nights.
  - Then a compact hourly list for a chosen night.
- **Data:**
  - The iPhone is the source of truth for places and settings. The watch keeps the last snapshot it received.
  - There is no place editing and no location request on the watch. "Current location" is the phone's last rounded fix, which arrives in the snapshot.
- **Forecast:** the watch fetches it itself through the Kit's `OpenMeteoClient`. It uses the same requests and the same coordinates rounded to 2 decimals, and a 1-hour cache in the watch's App Group.
- **Complications** come in four styles:
  - `accessoryCircular`: a gauge for the better score, or the chosen one;
  - `accessoryRectangular`: tonight, dots and best window;
  - `accessoryInline`;
  - `accessoryCorner`: a gauge.
  - Each uses "Same as app" or a chosen place, and reuses `TonightEntryContent` and the Kit's widget logic.
- **No evening alert on the watch:** the iPhone's notification already mirrors to the watch.

## Global Constraints

- **Watch app:** deployment target `WATCHOS_DEPLOYMENT_TARGET = 10.0`. Standard device archs must include `arm64_32`, which the Series 4 (Watch4,2) needs.
  - Verify with `lipo -archs` on the built binary.
  - Never raise the target above 10.0.
- **Bundle ids:**
  - watch app `org.davemercer.astroforecast.watchkitapp`;
  - watch complications `org.davemercer.astroforecast.watchkitapp.complications`;
  - `WKCompanionAppBundleIdentifier = org.davemercer.astroforecast`.
- **Watch App Group:** `group.org.davemercer.astroforecast.watch`, shared by the watch app and its complications. The iOS and Mac groups are unchanged.
- **Signing:** team `439DFSB44F`, Automatic.
- **Kit:** stays Foundation-only. New shared types go in the Kit if they are pure data.
- **Strings:** use the one `AstroForecast/Localizable.xcstrings`. New strings get fr, de, nl, pt-BR and es, marked `needs_review`, and the localization check must pass.
- **Privacy:** no new destinations.
  - The phone sends the watch the place names and coordinates (already rounded) and the settings.
  - PRIVACY.md gains one sentence about this.
- **iOS, iPad and Mac behaviour:** unchanged except for sending the snapshot.
- **Commits:** each commit message ends with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **First launch before any snapshot has arrived.** The watch shows "Open AstroForecast on your iPhone", never a blank screen or a crash. Test in Task 3.
2. **The selected place was deleted on the phone.** The watch falls back the same way as the phone and the widget: `WidgetPlace.resolve`. Test in Task 3.
3. **The watch is offline with a cache.** It shows the cached scores marked "Can't update" after 6 hours, the same rule as the widget. Test in Task 3.
4. **A Series 4 install.** The binary contains `arm64_32` and its minimum OS is 10.0. Check in Task 5.
5. **The snapshot is large or changes often.** The phone sends only on change, de-duplicates identical snapshots, and uses `updateApplicationContext` (latest wins). Test in Task 2.

---

### Task 1: Kit `WatchSnapshot`

**Files:** Create `AstroForecastKit/Sources/AstroForecastKit/Watch/WatchSnapshot.swift`. Test in `AstroForecastKit/Tests/AstroForecastKitTests/WatchSnapshotTests.swift`.

**Interfaces:**
- Produces `public struct WatchSnapshot: Codable, Equatable, Sendable`, with these fields:
  - `current: Place?`
  - `saved: [Place]`
  - `selectedPlaceID: UUID?`
  - `temperatureUnitKey: String?` (nil = automatic)
  - `speedUnitKey: String?`
  - `timeDisplayUTC: Bool`
  - `ignoreMoonForDeepSky: Bool`
  - `version: Int` (= 1)
- Also produces these functions:
  - `public func encoded() throws -> [String: Any]`, for WatchConnectivity: one key, `"snapshot"`, holding JSON `Data`.
  - `public init?(context: [String: Any])`.
- Use the unit keys the app already uses ("C", "F", "kn", …). Check `SettingsKey` and `AppSettings.temperatureUnits` and `speedUnits`.

- [ ] Write tests: `roundTripsThroughContext`, `rejectsMissingOrCorruptContext`, `rejectsNewerVersion` (version 2 → nil).
- [ ] RED: run `swift test --filter WatchSnapshotTests`.
- [ ] Implement.
- [ ] Run the tests again until they pass (GREEN).
- [ ] Commit `feat(kit): watch snapshot`.

### Task 2: iPhone sends the snapshot

**Files:**
- Create `AstroForecast/App/WatchSync.swift`, iOS only (`#if os(iOS)`), with the `WCSession` delegate.
- Modify `AstroForecast/App/AppModel.swift`, to send on changes using the same observation that reloads widgets.
- Test in `AstroForecastTests/WatchSyncTests.swift`.

**Interfaces:**
- `protocol WatchContextSending { func send(_ context: [String: Any]) throws }`, with a `WCSession` implementation that is a no-op when the watch is not paired or the app is not installed.
- `final class WatchSync` with these members:
  - `init(sender: WatchContextSending)`
  - `func update(_ snapshot: WatchSnapshot)`, which sends only when the snapshot differs from the last one sent.
- AppModel builds the snapshot from `PlaceStore` and `AppSettings`. It sends at launch and on any change to places, the selection or the settings.

- [ ] Write tests: `sendsOnFirstUpdate`, `skipsIdenticalSnapshot`, `sendsWhenPlacesChange`, and `appModelSendsOnSettingsChange` (with a fake sender).
- [ ] RED, implement, GREEN.
- [ ] Run the iOS and Mac tests. The Mac must still build; WatchSync is iOS only.
- [ ] Commit `feat(app): send places and settings to the watch`.

### Task 3: Watch app

**Files:**
- `project.yml`:
  - Add the `AstroForecastWatch` target: type `application`, platform watchOS, deployment target 10.0, bundle id per Global Constraints.
  - Embed it in the iOS app as the companion watch app (XcodeGen `dependencies` with `embed: true` for the watch app, iOS destination only).
  - Add its entitlements (the watch App Group).
  - Add `Localizable.xcstrings` as a resource.
  - Add a watch test target, `AstroForecastWatchTests`, hosted.
  - Add a scheme `AstroForecastWatch`.
- Create `AstroForecastWatch/`:
  - `AstroForecastWatchApp.swift`;
  - `WatchStore.swift`: receives the snapshot through the `WCSession` delegate, persists it to the group container as `snapshot.json`, and exposes it as `@Observable`;
  - `WatchForecastModel.swift`: loads the forecast through `OpenMeteoClient` with a `ForecastCache` in the group's `Library/Caches/forecasts`, and builds nights with `ForecastBuilder.build` and `ScoringOptions(ignoreMoon…)`;
  - `TonightView.swift`;
  - `NightsListView.swift`;
  - `NightHoursView.swift`.
- Compile the display helpers into the watch target from the app, without duplicating them:
  - `RatingDisplay.swift`;
  - `Formatters.swift`;
  - `LimitingFactorText.swift`;
  - `MoonText.swift`.
  - If any of these depends on app-only types, refactor it to take plain values, as was done for the widget.

**Behaviour:**
- **Place:** resolved with `WidgetPlace.resolve(.sameAsApp, current:saved:appSelected:)`.
- **Screens:**
  1. **Tonight:** place name, "Tonight", Planetary and Deep sky dot rows with rating words, best window (`Formatters.compactInterval`), the limiting reason for each score, and "as of HH:mm".
  2. **Next nights:** a vertical page or list. Each row shows the date and two dot rows.
  3. **Hourly:** tapping a night pushes it. Each row shows the time, planetary, deep sky and cloud %.
- **States:**
  - no snapshot: "Open AstroForecast on your iPhone";
  - no places: the same message;
  - loading;
  - fetch failed with no cache: "Can't update";
  - stale over 6 h: dim, and "Can't update" replaces "as of";
  - no dark hours: "No dark hours tonight".
- **Refresh:** on appear and on scene activation, through the 1-hour cache. A crown or pull refresh is optional.
- **Time zone and units:** the time zone follows the snapshot's UTC flag. Units follow the snapshot's unit keys, falling back to the watch's locale, with the same resolution as `SharedSettingsReader`. Extract the resolver if needed.

- [ ] Write tests (watch test target, or app-target tests over the pure models):
  - `noSnapshotShowsSetUp`
  - `deletedSelectionFallsBack`
  - `staleAfterSixHoursWhenFetchFails`
  - `snapshotPersistsAcrossLaunch`
  - `unitsFollowSnapshot`
- [ ] RED, implement, GREEN.
- [ ] Run the tests on the watch simulator: `xcodebuild test -scheme AstroForecastWatch -destination 'platform=watchOS Simulator,name=Apple Watch Series 9 (41mm)'`, or whichever watch simulator exists. iOS, Mac and Kit tests must stay green.
- [ ] Take screenshots of Tonight, Next nights and Hourly on the watch simulator, in dark mode, with London. Save them to the scratchpad `watch/` folder.
- [ ] Commit `feat(watch): Apple Watch app`. Two commits are OK.

### Task 4: Watch complications

**Files:**
- `project.yml`:
  - Add the `AstroForecastWatchComplications` app-extension target: watchOS 10, widgetkit-extension, bundle id per Global Constraints.
  - Give it the watch App Group entitlement.
  - Embed it in the watch app.
- Create `AstroForecastWatchComplications/`:
  - the bundle;
  - the provider, which reuses `TonightEntryContent.makeContent` and `timelineEntries`, reading the snapshot from the watch group instead of iOS `PlacesSnapshot` and settings;
  - the views for the four accessory families.
- Make `TonightEntryContent.makeContent` take its inputs as values, so that it can serve both the iOS widget and the watch complications. Keep iOS behaviour and tests unchanged.

**Behaviour:**
- **Configuration:** the place is "Same as app" (default) or a saved place, via an AppIntent where watchOS 10 supports `AppIntentConfiguration`. Otherwise the complication follows the app.
- **Reloads:** the reload points are `WidgetSchedule.reloadDates`. The watch app calls `WidgetCenter.shared.reloadAllTimelines()` after a snapshot arrives or a forecast loads.
- **Tap:** opens the watch app.

- [ ] Write tests: `complicationContentFromWatchSnapshot`, and `iosWidgetContentUnchanged` (the existing tests stay green).
- [ ] RED, implement, GREEN.
- [ ] Render all four families with `ImageRenderer` to the scratchpad, in English and es.
- [ ] Commit `feat(watch): complications`.

### Task 5: Device build, install and docs

- [ ] Build for the device:
  `xcodebuild -project AstroForecast.xcodeproj -scheme AstroForecast -configuration Debug -destination 'generic/platform=iOS' -allowProvisioningUpdates build`
  This embeds the watch app.
- [ ] Confirm the watch binary is right:
  - `lipo -archs` includes `arm64_32`;
  - `otool -l` shows `LC_BUILD_VERSION` with minos 10.0.
- [ ] Install the iOS app on the iPhone with devicectl. watchOS installs the companion automatically when "Automatic App Install" is on. Otherwise use `xcrun devicectl device install app --device <watch UDID> <watch .app>`, or report that the user must install it from the iPhone's Watch app.
- [ ] Update the docs:
  - README: features (Apple Watch and complications) and a watch screenshot `docs/images/watch.png` (simulator, London, en_GB).
  - CLAUDE.md:
    - the watch scheme and test command;
    - the arm64_32 / watchOS 10.0 rule ("never raise above 10.0: the owner's Series 4");
    - the watch App Group;
    - extend the screenshot rule to cover the watch.
  - PRIVACY.md: one sentence saying the iPhone sends places and settings to your paired watch, which fetches the forecast with the same rounded coordinates.
- [ ] Run all checks on every platform.
- [ ] Commit `docs: Apple Watch app`.
