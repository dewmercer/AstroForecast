# AstroForecast Mac App and Widgets Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship a native Apple silicon Mac version of AstroForecast and WidgetKit widgets for iPhone, iPad and Mac, all sharing one codebase and one set of places and settings.

**Architecture:**
- The existing app target becomes multiplatform (iOS and macOS), with platform differences behind `#if os`.
- A new widget extension (iOS and macOS) reads places, settings and the forecast cache from an App Group container.
- Night selection and the widget's pure logic (summary, reload schedule, place resolution, deep link) live in AstroForecastKit. Both the app and the widget call that logic, so their answers always match.

**Tech Stack:** Swift 6.4, SwiftUI, Observation, WidgetKit, AppIntents, Swift Testing, XcodeGen, Xcode 27.2.

**Spec:** `docs/superpowers/specs/2026-12-10-mac-app-and-widgets-design.md`. Read it alongside the v1 spec `docs/superpowers/specs/2026-12-09-astroforecast-design.md`.

## Global Constraints

- **Mac:** Apple silicon only, `ARCHS[sdk=macosx*] = arm64`, deployment target macOS 14.0. iOS stays at 17.0.
- **Bundle ids:** the app is `org.davemercer.astroforecast` on both platforms. The widget is `org.davemercer.astroforecast.widgets`.
- **App Group:** iOS `group.org.davemercer.astroforecast`, macOS `439DFSB44F.org.davemercer.astroforecast`. Both are chosen in one helper, `AppGroup.identifier`.
- **Signing:** team `439DFSB44F`, `CODE_SIGN_STYLE: Automatic`, for every target.
- **Kit:** AstroForecastKit stays Foundation-only. It must not import SwiftUI, WidgetKit or AppIntents.
- **Strings:** one String Catalog (`AstroForecast/Localizable.xcstrings`), compiled into both the app and the widget. Every new string has fr, de, nl, pt-BR and es marked `needs_review`, and `scripts/check-localizations.py` must pass.
- **Privacy:** no new destinations. Widgets use the same Open-Meteo requests with coordinates rounded to 2 decimals. The widget never requests location.
- **Widget refresh:** reload points are hourly from dusk − 2 h until dawn, every 3 h by day, and local noon. A reload refetches only if the cache is older than 3600 s. A widget is "stale" when a fetch fails and the cached forecast is older than 6 h.
- **Deep link:** `astroforecast://night?place=<uuid>&date=yyyy-MM-dd`. The date is read in the place's time zone.
- **Commits:** each commit message ends with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- **README screenshots:** follow the CLAUDE.md rule. Retake any image whose screen changes, and add Mac and widget shots in Task 9.

## Review Focus

1. **Existing users must keep their places and settings when they update.** The migration has to be idempotent, never overwrite data already in the group container, and survive a half-finished first run. Tests are in Task 2.
2. **Widget with no places, a deleted place, or no current-location fix.** It shows "Open AstroForecast to choose a place", or the defined fallback. It never crashes or shows blanks. Tests are in Task 3.
3. **A place whose time zone differs from the device's** (e.g. viewing Sydney from London). The widget's "tonight", its reload points at dusk and noon, and the deep-link date must all use the place's zone. Tests are in Tasks 1, 3 and 5.
4. **Mac without location permission, or on first launch with no fix.** The app works with saved places, and Settings links to the right System Settings pane. Test in Task 7, plus a manual check.
5. **A deep link to a night no longer in the list** (an old widget tapped the next day). The app opens that place's default night without failing. Test in Task 5.

---

### Task 1: Kit: shared "tonight" rule and `TonightSummary`

**Files:**
- Create: `AstroForecastKit/Sources/AstroForecastKit/Forecast/TonightSummary.swift`
- Modify: `AstroForecastKit/Sources/AstroForecastKit/Forecast/ForecastModels.swift` (add `NightForecast.defaultNight(selected:in:)`)
- Modify: `AstroForecast/Forecast/ForecastViewModel.swift:63-66` (delegate to the Kit)
- Test: `AstroForecastKit/Tests/AstroForecastKitTests/TonightSummaryTests.swift`

**Interfaces:**
- Produces:
  - `extension NightForecast { public static func defaultNight(selected id: NightForecast.ID?, in nights: [NightForecast]) -> NightForecast? }`: the same rule as today's `ForecastViewModel.night(selected:in:)`.
  - `public struct TonightSummary: Sendable, Equatable`, with:
    - `placeID: UUID`
    - `placeName: String`
    - `timeZone: TimeZone`
    - `night: NightForecast`
    - `nextNights: [NightForecast]` (at most 2)
    - `fetchedAt: Date`
    - `isStale: Bool`
  - `public static func make(place: Place, nights: [NightForecast], fetchedAt: Date, fetchFailed: Bool, now: Date) -> TonightSummary?`
- `isStale == fetchFailed && now.timeIntervalSince(fetchedAt) > 6 * 3600`.

- [ ] **Step 1: Write the failing tests** in `TonightSummaryTests`:
  - `usesFirstNightWithDarkHours`: the first night has empty `hours`, so `summary.night` is the second night.
  - `nextNightsAreTheTwoAfter`
  - `noDarkNightGivesNil`
  - `staleOnlyWhenFetchFailedAndOlderThanSixHours`, which checks three cases:
    - fetch failed and 6 h + 1 s old: stale;
    - fetch failed and 5 h old: not stale;
    - fetch succeeded and 10 h old: not stale.
  - `placeZoneIsKept`: a Sydney place gives `timeZone.identifier == "Australia/Sydney"`.
- [ ] **Step 2: Run** `cd AstroForecastKit && swift test --filter TonightSummaryTests`. Expected: FAIL, does not compile.
- [ ] **Step 3: Implement** `defaultNight` and `TonightSummary.make`. Change `ForecastViewModel.night(selected:in:)` to call `NightForecast.defaultNight` (keep the static as a thin wrapper so `NightSelectionTests` pass unchanged).
- [ ] **Step 4: Run** the Kit tests and the app tests (see CLAUDE.md). Expected: all pass.
- [ ] **Step 5: Commit** `feat(kit): shared tonight rule and TonightSummary`.

### Task 2: App Group storage, one-time migration, remembered place (iOS)

**Files:**
- Create: `AstroForecast/Shared/AppGroup.swift` (compiled into the app and, from Task 4, the widget)
- Create: `AstroForecast/Shared/SharedStorageMigration.swift`
- Create: `AstroForecast/AstroForecast.entitlements` (App Group)
- Modify: `AstroForecast/App/AppModel.swift:28-45` (convenience init uses the group container and the suite defaults, and runs the migration first)
- Modify: `AstroForecast/Settings/AppSettings.swift` (add `selectedPlaceID: UUID?` under key `selectedPlaceID`)
- Modify: `AstroForecast/Forecast/ForecastViewModel.swift` (`selectedPlaceID` reads and writes through `AppSettings`)
- Modify: `project.yml` (entitlements; `AstroForecast/Shared` source path)
- Test: `AstroForecastTests/SharedStorageMigrationTests.swift`, `AstroForecastTests/AppSettingsTests.swift`

**Interfaces:**
- Produces:
  - `enum AppGroup`, with:
    - `static var identifier: String` (per-platform, see Global Constraints);
    - `static func containerURL(fileManager: FileManager = .default) -> URL?`;
    - `static func defaults() -> UserDefaults?`.
  - `struct SharedStorageMigration`:
    - `init(oldDefaults: UserDefaults, newDefaults: UserDefaults, oldSupport: URL, newSupport: URL, fileManager: FileManager = .default)`
    - `func runIfNeeded()`
    - The flag key is `migratedToAppGroup`.
  - `AppSettings.selectedPlaceID: UUID?`
- Paths: `places.json` lives at `<group>/Library/Application Support/places.json`. The forecast cache lives at `<group>/Library/Caches/forecasts/`. The old cache is not copied.
- Keys copied: every key in `AppSettings.Key`. Copy a key only if it exists in the old store and is absent in the new one.

- [ ] **Step 1: Write the failing tests:**
  - `migratesPlacesAndSettingsOnce`: the old store has `places.json` and `speedUnit = "kn"`. After `runIfNeeded()`, the new store has both and the flag is true. A second run does not copy again: change the old file, rerun, and the new file is unchanged.
  - `neverOverwritesNewData`: the new store already has `speedUnit = "mph"`, and it stays `"mph"`.
  - `resumesAfterPartialRun`: the places file was already copied but the flag isn't set. The run copies the settings and sets the flag without error.
  - `selectedPlacePersists`: set it, rebuild `AppSettings` from the same defaults, and the value is still there.
- [ ] **Step 2: Run** the app tests. Expected: FAIL, does not compile.
- [ ] **Step 3: Implement** the code above.
  - Tests use temp directories and `UserDefaults(suiteName: UUID().uuidString)`.
  - If `AppGroup.containerURL()` is nil (e.g. unsigned test host), `AppModel` falls back to the current locations.
  - `ForecastViewModel` gets its selection from `AppSettings`, so the app reopens on the last viewed place.
- [ ] **Step 4: Run** all three checks. Then install on the iPhone 17e simulator over a build of the previous commit that has a saved place, and confirm the place survives (manual, noted in the report).
- [ ] **Step 5: Commit** `feat(app): shared App Group storage with one-time migration; remember the selected place`.

### Task 3: Kit: widget logic (place resolution, reload schedule, deep link)

**Files:**
- Create: `AstroForecastKit/Sources/AstroForecastKit/Widget/WidgetPlace.swift`
- Create: `AstroForecastKit/Sources/AstroForecastKit/Widget/WidgetSchedule.swift`
- Create: `AstroForecastKit/Sources/AstroForecastKit/Widget/NightLink.swift`
- Test: `AstroForecastKit/Tests/AstroForecastKitTests/WidgetLogicTests.swift`

**Interfaces:**
- Produces:
  - `public enum WidgetPlaceChoice: Hashable, Sendable { case sameAsApp, currentLocation, saved(UUID) }`
  - `public enum WidgetPlace { public static func resolve(_ choice: WidgetPlaceChoice, current: Place?, saved: [Place], appSelected: UUID?) -> Place? }`, with these rules:
    - `sameAsApp`: the app's selection, else current, else the first saved place.
    - `currentLocation`: current, else the first saved place.
    - `saved(id)`: that place, else the `sameAsApp` result.
    - `nil` only when there are no places at all.
  - `public enum WidgetSchedule { public static func reloadDates(after now: Date, night: NightForecast, timeZone: TimeZone) -> [Date] }`, with these rules:
    - Sorted, all after `now`, covering until the next local noon after `now`.
    - On the hour from dusk − 2 h until dawn.
    - Every 3 h otherwise, on the hour (00, 03, 06, … local).
    - The next local noon is always included.
    - "Dusk" and "dawn" are the first and last entries of the night's dark `hours` (`NightForecast.hours`; `NightWindow` itself has only noon-to-noon `start`/`end` and a `darkness` class). If `hours` is empty, there is no hourly stretch.
  - `public struct NightLink: Equatable, Sendable`, with `placeID: UUID` and `date: DateComponents` (year, month, day), plus:
    - `public init(placeID: UUID, nightStart: Date, timeZone: TimeZone)`
    - `public init?(url: URL)`
    - `public var url: URL`
    - `public func matches(_ night: NightForecast, timeZone: TimeZone) -> Bool`
- Note: night assembly is already in the Kit (`ForecastBuilder.build`); the spec's "move NightAssembly" needs no new code.

- [ ] **Step 1: Write the failing tests:**
  - **Place resolution:** `resolveSameAsApp`, `resolveFallsBackWhenSavedDeleted`, `resolveCurrentWithoutFixUsesFirstSaved`, `resolveNoPlacesIsNil`.
  - **Schedule:**
    - `scheduleHourlyThroughTheNight`: London in December, now 15:00. It includes 16:00 through 06:00 hourly and 12:00 the next day.
    - `scheduleThreeHourlyByDay`: now 08:00, so 09:00 and 12:00.
    - `scheduleUsesPlaceZone`: Sydney viewed from a UTC device gives noon at 12:00 Sydney time.
    - `scheduleMidnightSunHasNoNightHourly`: there is no dark interval, so the reload points are 3-hourly plus noon.
  - **Deep link:**
    - `linkRoundTrips`: url → init?(url:) gives an equal value.
    - `linkDateInPlaceZone`: Sydney's night starting at 12:00 local on the 11th gives `date` = 11, even on a UTC device.
    - `linkRejectsJunk`: a wrong scheme, a missing place and a bad date each give nil.
- [ ] **Step 2: Run** `swift test --filter WidgetLogicTests`. Expected: FAIL.
- [ ] **Step 3: Implement.** For the schedule:
  1. Build the candidate hours with `Calendar` in the place's zone.
  2. Add noon.
  3. De-duplicate and sort.
  4. Drop anything at or before `now`.
- [ ] **Step 4: Run** the Kit tests. Expected: pass.
- [ ] **Step 5: Commit** `feat(kit): widget place resolution, reload schedule and night links`.

### Task 4: iOS widget extension

**Files:**
- Create the directory `AstroForecastWidgets/`, containing:
  - `AstroForecastWidgets.swift` (the `@main` WidgetBundle);
  - `TonightProvider.swift` (AppIntentTimelineProvider);
  - `TonightIntent.swift` (WidgetConfigurationIntent: place, score);
  - `TonightWidgetViews.swift` (small, medium, accessoryRectangular, accessoryCircular, accessoryInline);
  - `Info.plist`;
  - `AstroForecastWidgets.entitlements` (App Group).
- Create: `AstroForecast/Shared/SharedSettingsReader.swift` (read-only struct over `AppGroup.defaults()`)
- Create: `AstroForecast/Shared/WidgetReloader.swift` (`protocol WidgetReloading { func reloadAll() }`, plus a WidgetKit implementation)
- Modify: `project.yml`:
  - add the `AstroForecastWidgets` app-extension target with bundle id `org.davemercer.astroforecast.widgets`;
  - add its sources: `AstroForecastWidgets`, `AstroForecast/Shared`, `AstroForecast/Forecast/LimitingFactorText.swift`, `AstroForecast/Forecast/MoonText.swift`, `AstroForecast/Settings/Formatters.swift`, the rating label/color helpers and `AstroForecast/Localizable.xcstrings`;
  - embed it in the app and add it to the scheme.
- Modify: `AstroForecast/App/AppModel.swift` (call `reloader.reloadAll()` after a refresh, and after place and settings changes)
- Test: `AstroForecastTests/SharedSettingsReaderTests.swift`, `AstroForecastTests/TonightProviderTests.swift` (the test target compiles `TonightProvider.swift`'s pure entry builder; keep WidgetKit types out of that function)

**Interfaces:**
- Consumes: Task 1 `TonightSummary.make`; Task 3 `WidgetPlace.resolve`, `WidgetSchedule.reloadDates`, `NightLink`; Task 2 `AppGroup`.
- Produces:
  - `struct SharedSettingsReader`, with:
    - `init(defaults: UserDefaults)`
    - `speedUnit: UnitSpeed`, `temperatureUnit: UnitTemperature`, `timeDisplay`, `ignoreMoonForDeepSky: Bool`, `selectedPlaceID: UUID?`
    - It resolves "Automatic (region)" units the same way `AppSettings` does. Extract a shared static function and use it in both.
  - `enum TonightEntryContent: Equatable { case summary(TonightSummary), setUp, chooseAPlace }`
  - `static func makeContent(choice: WidgetPlaceChoice, places: (current: Place?, saved: [Place]), settings: SharedSettingsReader, fetch: (Coordinate) async throws -> (ForecastBundle, servedFromCacheAfterError: Bool), now: Date) async -> TonightEntryContent`
- Display:
  - **Small:** the place, "Tonight", two dot rows with a rating word, and "as of HH:mm".
  - **Medium:** the small content plus best windows (with "1 h only") and reasons, and a strip of the next 2 nights.
  - **Rectangular:** "Tonight", the dots for both scores, and the best window.
  - **Circular:** a `Gauge` from 1 to 5 for the chosen score. "Both" shows the better of the two.
  - **Inline:** "Tonight: Good / Poor".
  - **Stale:** the dots are dimmed at 0.4 opacity and "Can't update" replaces "as of".
  - `widgetURL` uses `NightLink(...).url`.
- New strings: "Tonight", "as of %@", "Can't update", "Open AstroForecast to set up", "Open AstroForecast to choose a place", "Same as app", "Current location", "Place", "Score", "Both", plus the widget's display name and description.

- [ ] **Step 1: Write the failing tests:**
  - `readerMatchesAppSettings`: write each setting with `AppSettings`, then read it with `SharedSettingsReader` over the same suite. The values are equal, including automatic units under the en_US locale.
  - `contentSetUpWhenNotMigrated`: with an empty suite and no places, the content is `.setUp`.
  - `contentChooseAPlaceWhenNoPlaces`: with the migration flag set but no places, the content is `.chooseAPlace`.
  - `contentUsesIgnoreMoon`: a moonlit fixture with ignoreMoon set has a higher deep-sky rating than without it.
  - `contentStaleAfterFailedFetch`: a fetch that served the cache after an error, with the cache 7 h old, gives `isStale`.
- [ ] **Step 2: Run** the app tests. Expected: FAIL.
- [ ] **Step 3: Implement** the target, the provider, the intent and the views.
  - The provider's `timeline(for:in:)` calls `makeContent`, then returns entries at `WidgetSchedule.reloadDates` with policy `.after(lastDate)`.
  - The provider's `placeholder` is sample content from the bundled fixture.
  - Add all strings to the catalog in 5 languages.
- [ ] **Step 4: Run** all three checks.
  - Build and run on the iPhone 17e simulator and add each widget family.
  - Screenshot the Home Screen with the small and medium widgets (`w-home.png`), and the Lock Screen if the simulator allows it (`w-lock.png`), into the SDD workspace.
  - Repeat with `-AppleLanguages "(es)"` to check for truncation.
- [ ] **Step 5: Commit** `feat: iPhone and iPad widgets`.

### Task 5: Deep links open the right night

**Files:**
- Modify: `project.yml` (add `CFBundleURLTypes` with scheme `astroforecast`)
- Modify: `AstroForecast/App/AppModel.swift` (`func open(_ link: NightLink)`)
- Modify: `AstroForecast/Forecast/ForecastView.swift` (`.onOpenURL`)
- Test: `AstroForecastTests/DeepLinkTests.swift`

**Interfaces:**
- Consumes: Task 3 `NightLink`.
- Produces: `AppModel.open(_ link: NightLink) async`. It does the following:
  1. Selects the place. If the place is unknown, it is ignored.
  2. Loads the place.
  3. Sets `selectedNightID` to the night with `link.matches(night, timeZone: place's zone)`. If no night matches, it leaves the default.
  4. On iPhone, it pushes that night. On iPad and Mac, it selects it in the sidebar.

- [ ] **Step 1: Write the failing tests:**
  - `openSelectsPlaceAndNight`
  - `openUnknownPlaceDoesNothing`
  - `openPastNightFallsBackToDefault`, which is Review Focus 5.
  - `openUsesPlaceZone`: a Sydney place opened from a UTC test clock.
- [ ] **Step 2: Run** the app tests. Expected: FAIL.
- [ ] **Step 3: Implement.** On iPhone, push through the existing navigation path: add a `NavigationPath` or `selectedNightID`-driven `navigationDestination`, matching how the iPad uses `selectedNightID`.
- [ ] **Step 4: Run** all checks. Then, in the simulator, open the link with `xcrun simctl openurl booted "astroforecast://night?place=…&date=…"` and screenshot the result.
- [ ] **Step 5: Commit** `feat(app): open a night from a widget link`.

### Task 6: Make the app target multiplatform (Mac builds and tests)

**Files:**
- Modify: `project.yml`:
  - Set `supportedDestinations: [iOS, macOS]` on the app and test targets.
  - Use per-SDK settings: `ARCHS[sdk=macosx*]: arm64`, `MACOSX_DEPLOYMENT_TARGET: "14.0"`, and `TARGETED_DEVICE_FAMILY` for iOS only.
  - Split the Info.plist keys: iOS-only keys (UIBackgroundModes, BGTaskSchedulerPermittedIdentifiers, UILaunchScreen, orientations, scene manifest) apply only to iOS.
  - Add `AstroForecast/AstroForecast-macOS.entitlements`: app sandbox, `com.apple.security.network.client`, `com.apple.security.personal-information.location`, and the App Group (macOS id).
- Modify, wrapping iOS-only code in `#if os(iOS)` with a Mac alternative where one is needed:
  - `AstroForecast/App/BackgroundRefresh.swift` and its callers in `AppModel.swift` and `AstroForecastApp.swift`;
  - `ForecastView.swift`: `horizontalSizeClass` (on the Mac `usesSplitView` is always true), `.insetGrouped`, toolbar placements, `UIApplication.openSettingsURLString`;
  - `SettingsView.swift`: the settings URL, and hide the evening-alert section on macOS;
  - `PlacesView.swift`: `EditButton`, `.swipeActions`;
  - `AddPlaceView.swift`: `.textInputAutocapitalization`;
  - `.navigationBarTitleDisplayMode` in NightDetailView, AboutView, SettingsView, PlacesView and AddPlaceView;
  - `AstroForecastTests/BackgroundRefreshTests.swift` and `NotificationSchedulerTests.swift`: guard the whole file.
- Create: `AstroForecast/Shared/SystemSettingsLink.swift` (`static var locationServices: URL`). On iOS it is `UIApplication.openSettingsURLString`. On macOS it is `x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices`.

**Interfaces:**
- Produces: a Mac build of the existing app, plus `SystemSettingsLink.locationServices`.

- [ ] **Step 1: Write the failing test** `SystemSettingsLinkTests.macUsesSystemSettingsPane`, guarded with `#if os(macOS)`. It expects the URL's scheme to be `x-apple.systempreferences`.
- [ ] **Step 2: Run** `xcodebuild test -project AstroForecast.xcodeproj -scheme AstroForecast -destination 'platform=macOS,arch=arm64'`. Expected: build failure on the iOS-only APIs. This is the RED.
- [ ] **Step 3: Implement** the guards and the project changes until the Mac build and tests pass.
- [ ] **Step 4: Run** the iOS tests, the Mac tests and the localization check. All must pass. Also run `lipo -archs` on the built Mac binary. Expected: `arm64` only.
- [ ] **Step 5: Commit** `build: build the app for Apple silicon Macs`.

### Task 7: Mac app experience

**Files:**
- Modify: `AstroForecast/App/AstroForecastApp.swift`:
  - On macOS, use a single `Window("AstroForecast", id: "main")` scene with `.defaultSize(width: 1100, height: 720)` and a minimum content size of 900×600.
  - Add a `Settings { … }` scene that shows `SettingsView` in Mac form style, with `AppModel` injected into both scenes.
  - Add `.commands`:
    - File > New Place… ⌘N
    - View > Refresh ⌘R
    - the About item, which opens AboutView in a window.
- Modify: `ForecastView.swift`:
  - On Mac, the sidebar header buttons move to the window toolbar.
  - Night rows show a hover highlight (`.onHover`).
- Modify: `PlacesView.swift`. On Mac it is a sheet sized 420×480 with:
  - delete with the Delete key (`.onDeleteCommand`);
  - drag to reorder;
  - rename by double-click or the context menu.
- Create: `design/icon/icon-macos.svg`. Add the macOS icon slots to `AppIcon.appiconset` (macOS 1024 at 1x and 2x, or single-size) using the rendered PNG. macOS applies no mask, so draw the rounded rect and shadow per Apple's macOS template.
- Test: `AstroForecastTests/MacCommandsTests.swift`

**Interfaces:**
- Consumes: Task 6's Mac build.
- Produces: `AppModel.requestNewPlace()` and `AppModel.refreshNow()`, the entry points the commands call. Both are testable.

- [ ] **Step 1: Write the failing tests:**
  - `refreshNowForcesReloadRespectingThrottle`: `refreshNow()` calls the forecast load with `forceRefresh: true`.
  - `requestNewPlaceShowsAddPlace`: `requestNewPlace()` sets `isAddingPlace` to true.
- [ ] **Step 2: Run** the Mac tests. Expected: FAIL.
- [ ] **Step 3: Implement** the scenes, commands, toolbar, hover, the Places Mac behaviour and the icon.
- [ ] **Step 4: Run** all checks on both platforms.
  - Launch the Mac app (`open` the built .app).
  - Screenshot the main window (`mac-window.png`), Settings (`mac-settings.png`) and Places (`mac-places.png`) with `screencapture -l <windowid>` or `screencapture -R`. Grant location, or note it was denied, and confirm saved places still work.
- [ ] **Step 5: Commit** `feat(mac): window, settings, menus and Mac places editing`.

### Task 8: Widgets on the Mac

**Files:**
- Modify: `project.yml`:
  - `AstroForecastWidgets` gets `supportedDestinations: [iOS, macOS]`, Mac arm64 and macOS 14.
  - Add `AstroForecastWidgets/AstroForecastWidgets-macOS.entitlements`: sandbox, network client and the macOS App Group.
- Modify: `AstroForecastWidgets/TonightWidgetViews.swift`. Mac families are `systemSmall` and `systemMedium` only. Wrap the accessory families in `#if os(iOS)`.
- Test: the `TonightProviderTests` suite also runs on the Mac destination.

**Interfaces:**
- Consumes: Tasks 4 and 6.

- [ ] **Step 1: Make `TonightProviderTests` run on macOS.** Expected: it fails to build until the widget sources compile for macOS. This is the RED.
- [ ] **Step 2: Implement** the target changes and guards.
- [ ] **Step 3: Run** the tests on both platforms. Then build and run the Mac app, add the widget to the desktop, and screenshot it (`mac-widget.png`). Confirm in the Console or logs that there is no App Group access prompt.
- [ ] **Step 4: Commit** `feat(mac): desktop and Notification Center widgets`.

### Task 9: Docs, privacy and screenshots

**Files:**
- Modify: `PRIVACY.md`. Add one sentence: widgets fetch the same forecast in the background, with the same rounded coordinates. Also: places and settings are stored in an app-group container on the device that the widget can read. Set Last updated to the commit date.
- Modify: `README.md`:
  - Mac and widgets in the features list.
  - Add `docs/images/mac-window.png` and `docs/images/widgets.png` (an iPhone Home Screen with the small and medium widgets plus a Lock Screen shot if possible).
  - Retake any existing image whose screen changed.
- Modify: `CLAUDE.md`:
  - the Mac test command (`-destination 'platform=macOS,arch=arm64'`);
  - the widget target;
  - the App Group ids;
  - "Mac build is arm64 only";
  - the screenshot rule now covers Mac and widget shots.
- Modify: `AstroForecast/Settings/AboutView.swift`. One sentence on widgets, if the About text describes features. Translate it.

- [ ] **Step 1: Make the edits and take the screenshots.** Use the CLAUDE.md screenshot rules. Never commit temporary hooks.
- [ ] **Step 2: Run** all three checks on both platforms.
- [ ] **Step 3: Commit** `docs: Mac app and widgets in README, privacy and developer notes`.
