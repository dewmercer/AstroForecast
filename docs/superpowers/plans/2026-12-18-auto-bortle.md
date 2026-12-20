# Automatic Bortle class Implementation Plan (Kit and Apple apps)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** New places, and the current location as it moves, get their Bortle class from lightpollutionmap.info when the "Set Bortle class automatically" setting (default On) is on.

**Architecture:** A `LightPollutionClient` in the Kit fetches the sky brightness for a coordinate through the existing `HTTPFetching` seam and converts it to a class 1 to 9. A pure `AutoBortlePolicy` decides when a place needs a lookup. A small app-side `AutoBortle` service applies the result to `PlaceStore` and reports failures once. The key comes from a git-ignored xcconfig into Info.plist; with no key the lookup is skipped silently.

**Tech Stack:** Swift 6, Swift Testing, XcodeGen, String Catalogs (five languages), Python check scripts.

**Spec:** `docs/superpowers/specs/2026-12-18-auto-bortle-design.md`

**Scope.** This plan covers the Kit and the iPhone, iPad and Mac app (the watch and widgets only receive `Place.bortle`). The Windows (`windows/AstroForecast.Core`, `.ViewModels`, `.App`) and Android (`android/core`, `viewmodels`, `app`) ports are a second plan, written once this one has landed, because they copy the final Kit interfaces below and the API shape is not confirmed until Task 1. Nothing in this plan changes scoring, so the parity fixtures are untouched.

## Global Constraints

- Setting name `autoBortle`, default `true`. Off leaves behaviour exactly as today.
- Coordinates sent are rounded to 2 places (`Coordinate.rounded(toPlaces: 2)`).
- A class set by hand is never overwritten. Automatic classes are kept when the setting goes Off.
- The current location re-pulls when it has no class, when it is 10 km or more from its pull point (`AutoBortlePolicy.moveThresholdKilometres = 10`), and when the setting is turned on.
- A failed lookup (network, HTTP error, timeout, unreadable body) shows a message once per failure and retries at the next refresh; a stale current-location class (beyond 10 km) is cleared. A missing key skips the lookup with no message.
- The key is never committed, printed, logged or placed in a URL that is logged.
- Every new string is in en, fr, de, nl, pt-BR and es (`scripts/check-localizations.py`).
- Every new file starts with its repo-relative path, a Purpose comment, the copyright line and the SPDX line; every declaration is commented (`~/.claude/CLAUDE.md`). No such headers in `.md` files.
- Credit lightpollutionmap.info wherever Open-Meteo is credited: `AboutView.swift`, README Credits and Privacy, `PRIVACY.md`, `docs/app-store.md`.

## Review Focus

- A place saved while offline: no class, one message, no crash, the next refresh retries (Task 6).
- The user sets a class by hand on a place that has an automatic one, then changes the setting: the hand-set class survives (Tasks 4, 6).
- Turning the setting Off then On: current location looks up again, saved places that already have classes do not (Tasks 4, 6).
- A refresh while a lookup is in flight must not start a second lookup for the same place (Task 6).
- An existing `places.json` written before this change (no new fields) still loads, and the watch and widgets still decode the snapshot (Task 4).

---

### Task 1: Confirm the API and record it

**Files:**
- Create: `AstroForecast/Config/LightPollution.local.xcconfig` (git-ignored; Task 2 adds the ignore rule, so add the rule first in this task)
- Modify: `.gitignore`, `docs/superpowers/specs/2026-12-18-auto-bortle-design.md`

**Interfaces:**
- Produces: the confirmed endpoint, query parameters, layer name, response shape and brightness-to-class thresholds, written into the spec's "Lookup" paragraph. Tasks 3 and 4 use them.

- [ ] **Step 1: Add `AstroForecast/Config/*.local.xcconfig` to `.gitignore`**, then create `AstroForecast/Config/LightPollution.local.xcconfig` containing one line `LIGHTPOLLUTION_API_KEY = <key>`. Ask Dave for the key; do not echo it in any command output or commit.
- [ ] **Step 2: Make one request** to lightpollutionmap.info's raster query for London (51.51, -0.13), reading the key from the file in the shell without printing it. Make a second for a rural point (Kielder, 55.23, -2.58). Record the endpoint, parameters and the two response bodies' shape (not the key).
- [ ] **Step 3: Write the findings into the spec** (endpoint, layer, units of the number returned, and a threshold table from brightness to class 1 to 9 taken from the site's own legend). Run `git status` and confirm the xcconfig is not listed.
- [ ] **Step 4: Commit** the `.gitignore` and spec change only.

### Task 2: Carry the key into the app, and guard releases

**Files:**
- Create: `AstroForecast/Config/Shared.xcconfig`, `scripts/require-lightpollution-key.sh`
- Modify: `project.yml`, `scripts/make-dmg.sh`, `scripts/app-store-upload.sh`, `scripts/check-repo.py`, `scripts/test_check_repo.py`
- Test: `scripts/test_check_repo.py`

**Interfaces:**
- Produces: Info.plist key `LightPollutionAPIKey` (empty string when no key file); `scripts/require-lightpollution-key.sh` exits 1 with a clear message when the xcconfig is missing or its key is empty, 0 otherwise, printing nothing from the file.

- [ ] **Step 1: Write the failing test** in `scripts/test_check_repo.py`: `test_local_xcconfig_is_a_secret_file_name` asserts `check-repo.py` rejects a tracked path `AstroForecast/Config/LightPollution.local.xcconfig`.
- [ ] **Step 2: Run** `python3 -m unittest discover -s scripts -p 'test_*.py'`; expect that test to fail.
- [ ] **Step 3: Add `.+\.local\.xcconfig` to `SECRET_NAMES`** in `scripts/check-repo.py`. Run the suite again; expect pass.
- [ ] **Step 4: Create `Shared.xcconfig`** with `#include? "LightPollution.local.xcconfig"` and `LIGHTPOLLUTION_API_KEY ?=` default empty; point the app target's `configFiles` (Debug and Release) at it in `project.yml`, and add `LightPollutionAPIKey: $(LIGHTPOLLUTION_API_KEY)` to the app's generated Info.plist properties and to `Info-macOS.plist` (keep `check-mac-infoplist.py` passing).
- [ ] **Step 5: Create `require-lightpollution-key.sh`** and call it first from `make-dmg.sh` and `app-store-upload.sh` (the TestFlight scripts call the latter).
- [ ] **Step 6: Verify:** with the key file moved aside, `scripts/require-lightpollution-key.sh; echo $?` prints a message and `1`; with it back, prints `0` and no key. Run `xcodegen generate && python3 scripts/check-mac-infoplist.py`, then `python3 scripts/check-repo.py --all`.
- [ ] **Step 7: Commit.**

### Task 3: Kit light-pollution client

**Files:**
- Create: `AstroForecastKit/Sources/AstroForecastKit/LightPollution/LightPollutionClient.swift`, `.../LightPollution/BortleScale.swift`
- Test: `AstroForecastKit/Tests/AstroForecastKitTests/LightPollutionClientTests.swift`

**Interfaces:**
- Produces:
  - `public enum BortleScale { public static func bortleClass(forBrightness value: Double) -> Int }`, returning 1...9 from the Task 1 thresholds; negative and NaN input give 1 and 9 is the ceiling.
  - `public enum LightPollutionError: Error, Equatable { case missingKey, http(Int), decoding }`
  - `public struct LightPollutionClient: Sendable { public init(apiKey: String?, fetcher: HTTPFetching = URLSessionFetcher()); public func bortle(at coordinate: Coordinate) async throws -> Int }`. It rounds the coordinate to 2 places, throws `.missingKey` without any request when the key is nil or empty, `.http` for a non-2xx status, `.decoding` for an unreadable body, and passes `URLError` through.

- [ ] **Step 1: Write failing tests** with a stub `HTTPFetching` returning the Task 1 recorded bodies: `londonIsClassEightOrNine`, `kielderIsClassThreeOrLess` (use the recorded values), `eachThresholdBoundaryMapsToItsClass` (every boundary value and the value just below it), `missingKeyThrowsWithoutRequesting` (the stub records zero calls), `httpErrorIsReported` (500), `garbageBodyIsDecodingError`, `requestUsesCoordinateRoundedToTwoPlaces`, `keyIsNotLoggedInErrorDescription`.
- [ ] **Step 2: Run** `cd AstroForecastKit && swift test --filter LightPollutionClientTests`; expect failures for the missing types.
- [ ] **Step 3: Implement** both files to the interfaces above.
- [ ] **Step 4: Run** `cd AstroForecastKit && swift test`; expect all pass.
- [ ] **Step 5: Commit.**

### Task 4: Kit place fields and policy

**Files:**
- Modify: `AstroForecastKit/Sources/AstroForecastKit/Models/Place.swift`
- Create: `AstroForecastKit/Sources/AstroForecastKit/LightPollution/AutoBortlePolicy.swift`
- Modify: `AstroForecastKit/Sources/AstroForecastKit/Models/Coordinate.swift`
- Test: `AstroForecastKit/Tests/AstroForecastKitTests/AutoBortlePolicyTests.swift`, `.../PlaceTests.swift`

**Interfaces:**
- Produces:
  - `Place.bortleIsAutomatic: Bool` (default false) and `Place.bortlePulledAt: Coordinate?` (default nil), both added to `init` with defaults and Codable with `decodeIfPresent`, so older files and the watch and widget snapshots still decode.
  - `Coordinate.distanceKilometres(to other: Coordinate) -> Double` (haversine).
  - `public enum AutoBortlePolicy { public static let moveThresholdKilometres = 10.0; public static func needsLookup(for place: Place, settingOn: Bool) -> Bool }`: false when `settingOn` is false; false when the class was set by hand (`bortle != nil && !bortleIsAutomatic`); true when `bortle` is nil; for the current location, true when `bortlePulledAt` is nil or at least 10 km from `coordinate`; false otherwise.
  - `public static func applying(_ bortle: Int?, pulledAt: Coordinate, to place: Place) -> Place`, which sets `bortle`, `bortleIsAutomatic = true` and `bortlePulledAt` (a nil class clears all three) and returns the place unchanged if the place's class is hand-set.

- [ ] **Step 1: Write failing tests:** `decodesPlaceWithoutNewFields`, `roundTripsNewFields`, `distanceLondonToParisIsAbout344Km`, `settingOffNeverNeedsLookup`, `handSetClassNeverNeedsLookup`, `newPlaceWithoutClassNeedsLookup`, `savedPlaceWithAutomaticClassDoesNot`, `currentLocationUnderTenKmDoesNot`, `currentLocationAtTenKmDoes` (use a point 10.0 km north), `currentLocationWithoutPullPointDoes`, `applyingNeverReplacesHandSetClass`, `applyingNilClearsAutomaticClass`.
- [ ] **Step 2: Run** `swift test --filter AutoBortlePolicyTests`; expect failure.
- [ ] **Step 3: Implement** as specified.
- [ ] **Step 4: Run** `cd AstroForecastKit && swift test`; expect all pass.
- [ ] **Step 5: Commit.**

### Task 5: The setting

**Files:**
- Modify: `AstroForecast/Shared/SharedSettingsReader.swift` (`SettingsKey.autoBortle = "autoBortle"`, include in `all`), `AstroForecast/Settings/AppSettings.swift`, `AstroForecast/Settings/SettingsView.swift`, `AstroForecast/Localizable.xcstrings`
- Test: `AstroForecastTests/AppSettingsTests.swift`

**Interfaces:**
- Produces: `AppSettings.autoBortle: Bool`, default true when the key is absent, saved on change. Turning it on posts nothing itself; `AppModel` (Task 6) observes it.

- [ ] **Step 1: Write failing tests:** `autoBortleDefaultsToOn`, `autoBortleOffIsSaved`, `autoBortleOnAfterOffIsSaved`, using the file's existing in-memory `UserDefaults` helper.
- [ ] **Step 2: Run** `xcodegen generate && xcodebuild test ... -only-testing:AstroForecastTests/AppSettingsTests -quiet`; expect failure.
- [ ] **Step 3: Implement** the property (read `defaults.object(forKey:) as? Bool ?? true`), then a Settings `Toggle` titled "Set Bortle class automatically" in the observing section with the footer from the spec, and all five translations.
- [ ] **Step 4: Run** the suite plus `python3 scripts/check-localizations.py AstroForecast/Localizable.xcstrings AstroForecast/InfoPlist.xcstrings`; expect pass.
- [ ] **Step 5: Commit.**

### Task 6: The lookup service and its wiring

**Files:**
- Create: `AstroForecast/Places/AutoBortle.swift`
- Modify: `AstroForecast/Places/PlaceStore.swift`, `AstroForecast/App/AppModel.swift`, `AstroForecast/Places/AddPlaceView.swift`, `AstroForecast/Forecast/ForecastView.swift`, `AstroForecast/Localizable.xcstrings`
- Test: `AstroForecastTests/AutoBortleTests.swift`, `AstroForecastTests/PlaceStoreTests.swift`, `AstroForecastTests/AppModelTests.swift`

**Interfaces:**
- Consumes: `LightPollutionClient.bortle(at:)`, `AutoBortlePolicy.needsLookup(for:settingOn:)` and `.applying(_:pulledAt:to:)`.
- Produces:
  - `PlaceStore.applyAutomaticBortle(id: UUID, bortle: Int?, pulledAt: Coordinate)` (saved or current place; no-op when the class is hand-set) and `PlaceStore.setBortle(id:to:)` now marks the class hand-set (`bortleIsAutomatic = false`, `bortlePulledAt = nil`).
  - `@MainActor @Observable final class AutoBortle { init(client: LightPollutionClient, places: PlaceStore, settings: AppSettings); var failureNotice: Bool; func update(placeID: UUID) async; func updateAll() async; func dismissNotice() }`. `update` returns at once if a lookup for that id is already in flight, skips when the policy says no, applies the result, and on `LightPollutionError.missingKey` does nothing else; on any other error sets `failureNotice = true` once (not again until dismissed or a later success) and, for the current location beyond 10 km, clears the stale class.

- [ ] **Step 1: Write failing tests** with a stub client: `newPlaceGetsAutomaticClass`, `settingOffDoesNothing`, `handSetClassIsNotReplaced`, `failureSetsNoticeOnceAcrossTwoRefreshes`, `failureLeavesPlaceUncapped`, `missingKeyIsSilent`, `secondUpdateWhileInFlightMakesOneRequest`, `currentLocationRelookedUpAtTenKm`, `currentLocationNotRelookedUnderTenKm`, `staleClassClearedOnFailureBeyondTenKm`, `turningSettingOnLooksUpCurrentOnly` (saved places with classes untouched), `offlineSaveThenNextRefreshRetries`.
- [ ] **Step 2: Run** `-only-testing:AstroForecastTests/AutoBortleTests`; expect failure.
- [ ] **Step 3: Implement** `AutoBortle` and the `PlaceStore` changes. Build the app's `LightPollutionClient` from `Bundle.main.object(forInfoDictionaryKey: "LightPollutionAPIKey")` (empty string treated as nil).
- [ ] **Step 4: Wire it:** `AppModel.refreshOnce` calls `autoBortle.update(placeID:)` for the current place after `updateCurrentLocation`, concurrently with the forecast load; `AddPlaceView.add` calls it for a newly added place; `AppModel` observes `settings.autoBortle` and runs `updateAll()` when it turns on. When a lookup changes a class, `ForecastViewModel.placesChanged()` (existing) rebuilds the nights.
- [ ] **Step 5: Show the notice** as a dismissible banner in `ForecastView` using the offline banner's style, text "The sky brightness for this place couldn’t be downloaded, so the deep-sky score isn’t adjusted for light pollution." in five languages.
- [ ] **Step 6: Run** the full app suite on iPhone and the Mac destination from CLAUDE.md; expect pass. Run the localization check.
- [ ] **Step 7: Commit.**

### Task 7: Show which classes are automatic

**Files:**
- Modify: `AstroForecast/Places/PlacesView.swift`, `AstroForecast/Localizable.xcstrings`
- Test: `AstroForecastTests/PlacesRowTextTests.swift` (new; tests a small pure helper `BortleText.rowLabel(bortle:isAutomatic:) -> String` added to `AstroForecast/Places/BortleText.swift`)

- [ ] **Step 1: Write failing tests:** `rowLabelHandSetIsBortleN`, `rowLabelAutomaticAddsAutoMarker`, `rowLabelNilIsEmpty`.
- [ ] **Step 2: Run** the new suite; expect failure.
- [ ] **Step 3: Implement** the helper and use it in the place row; update the footer text under saved places to say classes are set automatically unless turned off, keeping the link, in five languages.
- [ ] **Step 4: Run** the app suite and the localization check; expect pass.
- [ ] **Step 5: Commit.**

### Task 8: Attribution, privacy and release notes

**Files:**
- Modify: `AstroForecast/Settings/AboutView.swift`, `AstroForecast/Localizable.xcstrings`, `README.md`, `PRIVACY.md`, `docs/app-store.md`, `docs/superpowers/specs/2026-12-10-light-pollution-design.md` (one line pointing to the new spec)

- [ ] **Step 1: About screen:** add a link row "Light pollution: lightpollutionmap.info" with the credit wording the site asks for (read from the site's help page), next to the Open-Meteo rows, in five languages.
- [ ] **Step 2: README:** add lightpollutionmap.info to Credits, update the Light pollution feature bullet and the Privacy paragraph (location now also goes to lightpollutionmap.info), and add the feature to the "Added in 1.2.0" list.
- [ ] **Step 3: `PRIVACY.md`:** add the service to the list at the top, to "Your location", and to the services table (what it receives: coordinates rounded to 2 places and the key; the setting can be turned off). Update the "so it contacts no service other than Open-Meteo" sentences that now omit it, and the last-updated date.
- [ ] **Step 4: `docs/app-store.md`:** update the privacy answers and the description text to name the new service.
- [ ] **Step 5: Verify:** `python3 scripts/check-localizations.py AstroForecast/Localizable.xcstrings AstroForecast/InfoPlist.xcstrings` passes, `python3 scripts/check-repo.py --all` passes, `grep -rn -i "no service other than Open-Meteo" PRIVACY.md README.md` finds nothing stale.
- [ ] **Step 6: Commit.**

### Task 9: Whole-feature check

- [ ] **Step 1:** `cd AstroForecastKit && swift test`, then the full iPhone and Mac suites and `python3 -m unittest discover -s scripts -p 'test_*.py'`; all pass.
- [ ] **Step 2: Release guard:** with the key file moved aside, confirm `scripts/make-dmg.sh --version 1.2.0 --skip-notarize` stops at the key message; restore the file.
- [ ] **Step 3: Hand check on the simulator** (London location set with `xcrun simctl location`): a new place gets a class labelled automatic; setting Off then adding a place leaves it unset; the network off shows the banner once; hand-setting a class replaces the label. Report each result.
- [ ] **Step 4:** Tell Dave the Windows and Android plan is next, and that it adds the GitHub Actions secret the Windows CI build needs for the key.
