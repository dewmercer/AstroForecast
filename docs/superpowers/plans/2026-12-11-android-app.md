# Astro Forecast for Android Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A sideloadable Android app (Kotlin, Jetpack Compose) that gives the same scores as the Swift Kit and matches the Windows app's features as far as Android allows.

**Architecture:** Three Gradle modules under `android/`: `core` (pure Kotlin/JVM port of the engine, checked against `windows/Parity`), `viewmodels` (pure Kotlin/JVM screen logic, ported from `windows/AstroForecast.ViewModels`), and `app` (Compose UI, location, WorkManager, Glance widgets). Port from the C# files named in each task (already adapted off Apple, same shapes); the Swift Kit wins where they differ.

**Tech Stack:** Kotlin, Gradle (Kotlin DSL + `libs.versions.toml`), JDK 21, Jetpack Compose + Material 3 (+ adaptive list-detail), Glance, WorkManager, kotlinx.serialization, kotlinx.coroutines, JUnit 5 (core, viewmodels), `java.time`. No Play services, no HTTP library (`HttpURLConnection`).

**Spec:** `docs/superpowers/specs/2026-12-11-android-app-design.md`

## Global Constraints

- Package/application id `org.davemercer.astroforecast.android`; Kotlin packages `org.davemercer.astroforecast.core.*`, `.viewmodels.*`, `.app.*`.
- minSdk 26, compileSdk/targetSdk 37; JDK 21 (install Temurin 21 if absent; don't build with 25 unless the toolchain supports it).
- `core` and `viewmodels` have **no Android dependencies**; they build and test with `./gradlew :core:test :viewmodels:test` on the Mac.
- Engine times are `Double` Unix seconds (as in C#), intervals `Interval(start: Double, end: Double)`, evening dates `java.time.LocalDate`, zones `java.time.ZoneId`.
- Parity: ratings, windows, limiting factors, decisions exact; intermediates within `1e-6`. The Swift engine is never changed for parity.
- Coordinates rounded to 2 decimals before any use or storage of the current location. Location permission is `ACCESS_COARSE_LOCATION` only.
- No network destination other than the Open-Meteo forecast, air-quality, model-spread and geocoding URLs the Kit uses. No analytics, crash reporting or update checks.
- All user-facing text comes from `AstroForecast/Localizable.xcstrings` or `android/Strings/Android.xcstrings`, looked up by catalog key, in en, fr, de, nl, pt-BR, es.
- Release signing reads `afStoreFile`, `afStorePassword`, `afKeyAlias`, `afKeyPassword` from `~/.gradle/gradle.properties`; the keystore lives at `~/.android/astroforecast-release.jks`, never in the repo or CI.
- `versionName "1.0"` (Apple marketing version), `versionCode 1`.
- Kit scoring changes are ported to C# **and** Kotlin in the same commit (CLAUDE.md rule, Task 20).
- Commit after each task on branch `android-app`, ending messages with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **Night straddling local midnight / DST change** (e.g. London on the last Sunday of October): the night's `eveningDate`, hours and deep links must match the Kit — pinned by an Astronomy test (Task 2) and a deep-link round trip on a DST night (Task 7).
2. **Offline with a stale cache:** the app shows the cached forecast with the stale banner, and the evening alert refuses to fire on `servedFromCacheAfterError` — tests in Tasks 6 and 12.
3. **Current location denied or turned off on first run with no saved places:** the app shows an empty state with "Add place" and a link to app settings, not a spinner or crash — test in Task 9 (`AppStore` with no places → `NightsState.NoPlace`) and emulator check in Task 14.
4. **A locale with comma decimals (de, fr, pt-BR, es) and 12-hour clocks:** numbers, coordinates and times format per locale, and coordinate entry accepts the Kit's parser input — tests in Tasks 7 and 9.
5. **A place deleted while it's the alert's place or a widget's fixed place:** the alert falls back to current location (Kit rule), the widget falls back to "Same as app" via `WidgetPlace.resolve` — tests in Tasks 7 and 12.

---

### Task 1: Gradle build, `core` module, models and the parity fixture loader

**Files:**
- Create: `android/settings.gradle.kts`, `android/build.gradle.kts`, `android/gradle/libs.versions.toml`, `android/gradle.properties`, Gradle wrapper (`gradlew`, `gradle/wrapper/*`), `android/core/build.gradle.kts`
- Create: `android/core/src/main/kotlin/org/davemercer/astroforecast/core/models/Models.kt` (port `windows/AstroForecast.Core/Models/Models.cs`)
- Create: `android/core/src/test/kotlin/.../core/ParityFixture.kt` (port `ParityFixture.cs`), `ModelsTest.kt` (port `ModelsTests.cs`)
- Modify: `.gitignore` (add `android/.gradle/`, `android/**/build/`, `android/local.properties`, `android/app/src/main/res/values*/strings.xml`, `*.jks`)

**Interfaces:**
- Produces: `data class Coordinate private constructor(latitude: Double, longitude: Double)` with `companion fun create(lat, lon): Coordinate?`, `rounded(places: Int)`, `forecastGrid`; `data class Place(id: UUID, name: String, coordinate: Coordinate, isCurrentLocation: Boolean = false, bortle: Int? = null)` serialised in the Apple/Windows JSON shape; `enum class Rating(val value: Int) { Bad(1)…Excellent(5) }` with `clamping(Double)`, `shifted(Int)`; `data class Interval(start: Double, end: Double)` with `duration`.
- Produces (tests): `ParityFixture.directory: File` (resolves `../../windows/Parity` from the module dir via a `parity.dir` system property set in `core/build.gradle.kts`), `ParityFixture.cases(): List<ParityCase>`, `ParityFixture.load(id): ParityExpected`, mirroring the C# record fields.

- [ ] **Step 1:** Install JDK 21 if `/usr/libexec/java_home -v 21` fails (`brew install --cask temurin@21`); create the wrapper with the current stable Gradle and AGP that support compileSdk 37; `android/local.properties` points at `~/Library/Android/sdk` (git-ignored).
- [ ] **Step 2: Write failing tests** — port `ModelsTests.cs`, plus `ParityFixtureTest.loadsEveryCase`: `assertEquals(11, ParityFixture.cases().size)` and `ParityFixture.load("london").nights.first().eveningDate == "2026-12-10"`.
- [ ] **Step 3:** Run `cd android && ./gradlew :core:test` — expect FAIL (unresolved references).
- [ ] **Step 4:** Implement `Models.kt` and the fixture loader (kotlinx.serialization, `ignoreUnknownKeys = false` so schema drift fails loudly).
- [ ] **Step 5:** Run `./gradlew :core:test` — PASS.
- [ ] **Step 6:** Commit `android: scaffold the Gradle build and port the models`.

### Task 2: Astronomy

**Files:**
- Create: `core/src/main/kotlin/.../core/astronomy/{AstroMath,Solar,Lunar,MoonRiseSet,NightCalendar}.kt` (port the C# files of the same names)
- Test: `AstronomyTest.kt`, `AstronomyParityTest.kt`, `NightCalendarTest.kt` (port `AstronomyTests.cs`, `AstronomyParityTests.cs`, `NightCalendarTests.cs`)

**Interfaces:**
- Produces: `AstroMath.julianDay(t: Double)`, `Solar.altitude(t, Coordinate)`, `Lunar.altitude(t, Coordinate)`, `Lunar.illumination(t)`, `MoonRiseSet.riseAndSet(Interval, Coordinate): MoonNight`, `enum Darkness`, `data class NightWindow(eveningDate: LocalDate, start: Double, end: Double, timeZone: ZoneId, darkInterval: Interval?, darkness: Darkness)`, `NightCalendar.nights(now: Double, count: Int, timeZone: ZoneId, coordinate: Coordinate): List<NightWindow>`.

- [ ] **Step 1: Write failing tests** — the ported suites, plus `nightAcrossOctoberDstChange`: London, `now` = 2026-10-24T12:00Z, the second night's `eveningDate == 2026-10-25` and `end - start` is 25 h (copy the Swift expectation by running `NightCalendarTests` logic in Swift if the C# suite lacks it).
- [ ] **Step 2:** `./gradlew :core:test --tests '*Astronomy*' --tests '*NightCalendar*'` — FAIL.
- [ ] **Step 3:** Port the five files.
- [ ] **Step 4:** Same command — PASS (the `AstronomyParity` values within `1e-6`).
- [ ] **Step 5:** Commit `android: port astronomy`.

### Task 3: Open-Meteo requests and decoders

**Files:**
- Create: `core/.../core/openmeteo/{WeatherModel,WeatherForecast,Requests,Decoders}.kt` (port `WeatherModel.cs`, `WeatherForecast.cs`, `Requests.cs`, `Decoders.cs`; include `ModelSpread`, `AirQuality`, `Geocoding`)
- Test: `OpenMeteoTest.kt` (port the decoder/request parts of `OpenMeteoTests.cs`)

**Interfaces:**
- Produces: `enum WeatherModel(apiValue)`, `data class WeatherHour(...)`, `data class WeatherForecast(timeZone: ZoneId, hours: List<WeatherHour>)`, `ForecastRequest.url(Coordinate, WeatherModel): String`, `AirQualityRequest.url(Coordinate)`, `ModelSpread.url(Coordinate)`, `ModelSpread.DISAGREEMENT = 40.0`, `GeocodingRequest.url(query, languageCode)`, `OpenMeteoDecoder.forecast(ByteArray, WeatherModel): WeatherForecast`, `AirQualityDecoder.aerosolOpticalDepth(ByteArray): Map<Double, Double>`, `ModelSpread.cloudSpread(ByteArray): Map<Double, Double>`, `GeocodingDecoder.results(ByteArray): List<GeocodingResult>`.

- [ ] **Step 1: Write failing tests** — ported suite, plus `requestUrlsMatchSwift`: for each parity case, `ForecastRequest.url` and `AirQualityRequest.url` equal the lines printed by `swift run --package-path AstroForecastKit ParityExport urls windows/Parity` (capture that output into `core/src/test/resources/parity-urls.txt` once and commit it).
- [ ] **Step 2:** `./gradlew :core:test --tests '*OpenMeteo*'` — FAIL.
- [ ] **Step 3:** Port the files.
- [ ] **Step 4:** PASS.
- [ ] **Step 5:** Commit `android: port the Open-Meteo requests and decoders`.

### Task 4: Seeing, transparency, dew and scoring

**Files:**
- Create: `core/.../core/seeing/{SeeingModel,TransparencyModel,DewModel,Scoring}.kt` (port the C# `Seeing/` files)
- Test: `ScoringTest.kt` (port `ScoringTests.cs`; add the Kit's `SeeingModelTests`, `TransparencyTests`, `DewTests` cases the C# lacks)

**Interfaces:**
- Produces: `SeeingModel.estimate(hour: WeatherHour, previous: WeatherHour?): SeeingEstimate`, `enum SeeingTerm`, `TransparencyModel.rating(hour, aod: Double?): Rating`, `DewModel.isRisk(hour): Boolean`, `sealed class LimitingFactor` with `parityString` (`cloud:80`, `haze:1.2`, `jetStream:41`, `gusts:12`, `moon:78`, `seeing`, `cooling`, `transparency`, `twilight`, `none`), `data class Score(rating, limitingFactor)`, `data class ScoringOptions(ignoreMoon: Boolean = false, bortle: Int? = null)`, `Scoring.planetary(...)`, `Scoring.deepSky(...)`, caps as in C#.

- [ ] **Step 1:** Write the failing tests. **Step 2:** run `--tests '*Scoring*'` — FAIL. **Step 3:** port. **Step 4:** PASS. **Step 5:** commit `android: port seeing, transparency, dew and scoring`.

### Task 5: Night assembly, best window, tonight, notification decider — and full parity

**Files:**
- Create: `core/.../core/forecast/{ForecastModels,ForecastBuilder}.kt`, `core/.../core/notifications/NotificationDecider.kt` (port the C# files)
- Test: `ForecastTest.kt` (port `ForecastTests.cs`), `ParityTest.kt` (port `ParityTests.cs`, JUnit 5 `@ParameterizedTest` over `ParityFixture.cases()`)

**Interfaces:**
- Consumes: Tasks 1–4.
- Produces: `data class ForecastBundle(weather: WeatherForecast, aerosol: Map<Double, Double>, fetchedAt: Double, cloudSpread: Map<Double, Double> = emptyMap())`, `HourForecast`, `enum Confidence`, `data class NightScore(rating, window: Interval?, limitingFactor)`, `data class NightForecast(window, hours, planetary, deepSky, confidence, seeingConfidence, moon, moonIlluminationAtMidnight, cloudSpread)` with `id = window.start`, `modelsDisagree`, `defaultNight(selected, nights)`; `ForecastBuilder.build(bundle, coordinate, now, options): List<NightForecast>`; `BestWindow.find(hours: List<Pair<Double, Rating>>): Pair<Rating, Interval>?`; `TonightSummary.make(place, nights, fetchedAt, fetchFailed, now): TonightSummary?` with `nextNights`, `advanced()`, `markedStale()`, `STALE_AFTER = 6*3600`; `enum ScoreKind`, `data class NotificationRule(enabled = false, placeId: UUID? = null, scoreKind = ScoreKind.Either, threshold = Rating.Good, hour = 16, minute = 0, bestNightOfWeek = false)` (the Kit's defaults; JSON keys `enabled, placeID, scoreKind, threshold, hour, minute, bestNightOfWeek`, a missing `bestNightOfWeek` decodes as false), `NotificationDecision`, `NotificationDecider.decide(tonight, placeId, rule, alreadySent: Set<String>)`, `NotificationDecider.bestNight(nights, placeId, rule, alreadySent)`.

- [ ] **Step 1:** Write `ParityTest.engineMatchesSwift` checking every field the C# test checks, collecting mismatches and failing with the first 20.
- [ ] **Step 2:** `./gradlew :core:test --tests '*Parity*'` — FAIL.
- [ ] **Step 3:** Port the files.
- [ ] **Step 4:** PASS for all 11 cases. A threshold-straddling hour follows the spec's rule (replace the fixture hour, note it in the test); don't touch Swift.
- [ ] **Step 5:** Commit `android: port night assembly and pass the parity fixtures`.

### Task 6: Forecast cache and client

**Files:**
- Create: `core/.../core/openmeteo/{ForecastCache,OpenMeteoClient}.kt` (port the C# files)
- Test: `OpenMeteoClientTest.kt` (port the client/cache parts of `OpenMeteoTests.cs`)

**Interfaces:**
- Produces: `interface HttpFetcher { suspend fun get(url: String): ByteArray }`, `class UrlConnectionFetcher(userAgent: String = "AstroForecast-Android") : HttpFetcher` (`HttpURLConnection`, 20 s timeouts, `Dispatchers.IO`), `class ForecastCache(directory: File)` with `load(coordinate, model)`, `save(bundle, coordinate, model)` (C# JSON shape), `data class ForecastResult(bundle, servedFromCacheAfterError: Boolean)`, `class OpenMeteoClient(fetcher, cache, now: () -> Double)` with `FRESHNESS = 3600.0`, `MANUAL_REFRESH = 600.0`, `suspend fun forecast(coordinate, model, forceRefresh): ForecastResult`, `suspend fun prefetch(coordinates, model)`, `suspend fun search(query, languageCode)`. Model-spread request failure → scored without it.

- [ ] **Step 1: Write failing tests** — ported suite, plus `networkFailureServesCacheMarked`: cache holds a 3-hour-old bundle, fetcher throws `IOException` → result has `servedFromCacheAfterError == true`; and `freshCacheSkipsNetwork`: 30-min-old bundle, fetcher records no calls.
- [ ] **Step 2–4:** FAIL → port → PASS (`--tests '*OpenMeteoClient*'`).
- [ ] **Step 5:** Commit `android: port the forecast cache and client`.

### Task 7: Sky, coordinate parser, observing log, widget logic

**Files:**
- Create: `core/.../core/sky/{Planets,MeteorShowers,LunarEclipses,DeepSkyCatalog,SkyTonight,SkyCache}.kt`, `core/.../core/input/CoordinateParser.kt`, `core/.../core/log/{ObservingLog,LogAccuracy}.kt`, `core/.../core/widget/{WidgetPlace,NightLink,WidgetSchedule}.kt`
- Test: `SkyTest.kt` (port `SkyTests.cs`), `CoordinateParserTest.kt` (port the Kit's `CoordinateParserTests.swift`), `ObservingLogTest.kt` (port `ObservingLogTests.cs` + Kit `LogAccuracyTests`), `WidgetLogicTest.kt` (port Kit `WidgetLogicTests.swift`)

**Interfaces:**
- Produces: `SkyTonight.compute(window: NightWindow, coordinate): SkyTonight`, `SkyCache(capacity = 32).sky(window, coordinate)`; `CoordinateParser.parse(text: String): Coordinate?`; `data class LogEntry` (Apple JSON shape, via kotlinx.serialization), `ObservingLog.encode/decodeAll/sorted`, `LogAccuracy.compute(entries)`; `sealed class WidgetPlaceChoice { SameAsApp; Fixed(id: UUID) }`, `WidgetPlace.resolve(choice, current, saved, lastViewed): Place?`; `data class NightLink(placeId: UUID, eveningDate: LocalDate)` with `toUri(): String` (`astroforecast://night?place=<uuid>&date=yyyy-MM-dd`) and `NightLink.parse(uri: String): NightLink?`; `WidgetSchedule.reloadDates(after, night, timeZone): List<Double>`.

- [ ] **Step 1: Write failing tests** — ported suites, plus `deletedFixedPlaceFallsBackToSameAsApp` (Review Focus 5), `nightLinkRoundTripsOnDstNight` (Review Focus 1), `parsesCommaDecimalAndDms` (`"51,5072 -0,1276"` per the Kit's behaviour — mirror exactly what the Swift parser accepts, `"51°30′26″N 0°7′39″W"`).
- [ ] **Step 2–4:** FAIL → port → PASS (`./gradlew :core:test`).
- [ ] **Step 5:** Commit `android: port sky, coordinate parsing, the log and widget logic`.

### Task 8: Android strings from the String Catalogs

**Files:**
- Create: `scripts/xcstrings-to-android.py`, `scripts/test_xcstrings_to_android.py`, `android/Strings/Android.xcstrings` (start with the Android-only keys listed below, all five languages, `needs_review`)
- Modify: `android/app/build.gradle.kts` is created in Task 13; here add a `generateStrings` Exec task in `android/build.gradle.kts` that Task 13 wires into `preBuild`.

**Interfaces:**
- Produces: `values/strings.xml` (English source) and `values-fr`, `values-de`, `values-nl`, `values-b+pt+BR`, `values-es`; resource name `s_` + first 16 hex digits of SHA-256 of the key (same digits as `StringKey.Name` in C#, lower-case, prefix `s_`). Specifiers: `%@`→`%s`, `%lld`/`%ld`/`%d`→`%d`, unnumbered specifiers numbered `%1$s`… when a string has more than one, positional `%2$@`→`%2$s`, `%%` kept; XML-escape and escape `'`, `"`, leading `@`/`?`. Also writes `res/xml/locales_config.xml`. `--check-sources android` fails on a key used in Kotlin (`strings["…"]`, `.t("…"`) that's in no catalog. Reuses `check-localizations.py` for language and specifier checks (import as the resw script does).
- Android-only keys to start with (more get added by later tasks): "Install unknown apps", "Alerts may arrive a few minutes after the set time: Android saves battery by batching background work.", "Open app settings", "Same as app", "Open-source libraries", "Licensed under the Apache License 2.0".

- [ ] **Step 1: Write failing tests** in `test_xcstrings_to_android.py`: name matches the resw name digits for `"Cloud %lld%%"`; `"Cloud %lld%%"` → `Cloud %d%%`; `"%@ · %@"` → `%1$s · %2$s`; `"Don't"` → `Don\'t`; missing `es` → exit 1 with the key listed.
- [ ] **Step 2:** `python3 -m unittest discover -s scripts -p 'test_*.py'` — FAIL.
- [ ] **Step 3:** Implement the script.
- [ ] **Step 4:** PASS; then `python3 scripts/xcstrings-to-android.py --out android/app/src/main/res AstroForecast/Localizable.xcstrings android/Strings/Android.xcstrings` exits 0 and `python3 scripts/check-localizations.py android/Strings/Android.xcstrings` passes.
- [ ] **Step 5:** Commit `android: generate string resources from the String Catalogs`.

### Task 9: `viewmodels` module — store, settings, strings, formats

**Files:**
- Create: `android/viewmodels/build.gradle.kts`, `viewmodels/src/main/kotlin/.../viewmodels/{AppStore,Strings,Formats}.kt` (port `AppStore.cs`, `Strings.cs`, `Formats.cs`)
- Test: `AppStoreTest.kt`, `FormatsTest.kt` (port the matching parts of `ViewModelTests.cs`, `PlacesSettingsTests.cs`)

**Interfaces:**
- Produces: enums `TemperatureUnit`, `SpeedUnit`, `CoordinateFormat`, `TimeDisplay`, `ClockFormat`; `data class AppSettings(...)` as in C# (`notificationRule`, `selectedPlaceId`, `weatherModel`, `ignoreMoonForDeepSky`, nullable units/clock = automatic); `class AppStore(directory: File)` with `saved`, `current`, `settings: StateFlow<AppSettings>`, `allPlaces`, `selectedPlace`, `addPlace`, `renamePlace`, `setBortle`, `movePlace(from, to)`, `deletePlace`, `updateCurrentLocation(coordinate, name)` (rounds to 2 dp), `clearCurrentLocation`, `updateSettings((AppSettings) -> AppSettings)`, `sentNightKeys`, `recordSent`, `changes: SharedFlow<Unit>`; JSON files `places.json`, `settings.json`, `sent-nights.json` in the C# shapes. `interface Strings { operator fun get(key: String): String }`, `class Text(strings, locale)` with `t(key, vararg args)` applying Apple specifiers (port `AppleFormat`); `class DisplayContext(locale: Locale, is24HourDevice: Boolean)`; `Formats` functions for temperature, speed, coordinates, times in place zone or UTC, rating names, limiting-factor text.

- [ ] **Step 1: Write failing tests** — ported cases, plus `currentLocationIsRoundedBeforeStorage` (51.50723, −0.12764 → 51.51, −0.13 in `places.json`), `germanLocaleUsesCommaDecimals` (coordinate `51,51° N`, temperature `3,5 °C` per C# output), `twelveHourClockInUsLocale`, `emptyStoreHasNoSelectedPlace` (Review Focus 3).
- [ ] **Step 2–4:** `./gradlew :viewmodels:test` FAIL → port → PASS.
- [ ] **Step 5:** Commit `android: port the store, settings and formats`.

### Task 10: `viewmodels` — nights, night detail, what's up, share text

**Files:**
- Create: `viewmodels/.../{NightsViewModel,NightViewModels,SkyText,ShareText}.kt` (port `NightsViewModel.cs`, `NightViewModels.cs`, `SkyText.cs`; `ShareText` ports the text half of `AstroForecast/Forecast/ForecastShare.swift`)
- Test: `NightsViewModelTest.kt` (port the matching parts of `ViewModelTests.cs`, `NewFeatureTests.cs`)

**Interfaces:**
- Consumes: `OpenMeteoClient`, `AppStore`, `Text`, `DisplayContext`.
- Produces: `enum NightsState { Loading, Loaded, Failed, NoPlace }`; `class NightsViewModel(client, store, text, display, scope: CoroutineScope)` exposing `state`, `nights: StateFlow<List<NightCardViewModel>>`, `detail: StateFlow<NightDetailViewModel?>`, `staleBanner`, `errorMessage`, `isRefreshing`, `selectPlace(id)`, `openNight(placeId, date)`, `load(forceRefresh)`, `rebuild()`, `selectNight(id)`; `NightCardViewModel` (date text, both ratings, factor texts, caption "Low confidence"/"Models disagree", faded flag); `NightDetailViewModel` (scores, windows text incl. "1 h only", grid rows: `List<GridRow(label, cells: List<GridCell(text, colorKey, accessibilityLabel, inBestWindow)>)>` with the Mac's rows, moon text, dew, disagreement sentence, `sky: List<String>` sections); `ShareText.make(night, place, text, display): String`.

- [ ] **Step 1: Write failing tests** — ported cases, plus `offlineShowsCachedForecastWithStaleBanner` (Review Focus 2: fake fetcher throws, cache has a 7-hour-old bundle → `state == Loaded`, `staleBanner != null`), `noPlacesGivesNoPlaceState`, `shareTextMatchesApple` (London fixture night → the exact string the Swift `ForecastShareTests` expects for that night).
- [ ] **Step 2–4:** FAIL → port → PASS.
- [ ] **Step 5:** Commit `android: port the nights and night detail view models`.

### Task 11: `viewmodels` — places, settings, log

**Files:**
- Create: `viewmodels/.../{PlacesViewModel,SettingsViewModel,LogViewModel}.kt` (port `Places.cs`, `SettingsViewModel.cs`, `LogViewModel.cs`)
- Test: `PlacesSettingsTest.kt`, `LogViewModelTest.kt`

**Interfaces:**
- Produces: `PlacesViewModel` (list, rename, reorder, delete, Bortle menu values `null, 1..9`, `search(query)` debounced 300 ms, `addFromCoordinates(text)` via `CoordinateParser`, `addFromResult(result)`); `SettingsViewModel` (each setting as a `StateFlow` + setter, option lists with localized names); `LogViewModel` (entries, `newEntry(from: NightForecast, place)`, `save`, `delete`, accuracy summary), storing `observing-log.json` (Apple log JSON) in the store directory.

- [ ] **Step 1–5:** ported tests (plus `deletingAlertPlaceClearsRulePlace` — Review Focus 5: rule `placeId` becomes `null`, so the Kit rule falls back to current location) → FAIL → port → PASS → commit `android: port the places, settings and log view models`.

### Task 12: `viewmodels` — evening check and its schedule

**Files:**
- Create: `viewmodels/.../EveningCheck.kt` (port `Alert.cs` `EveningCheck` and `AlertSettingsViewModel`; scheduling replaced by an interface)
- Test: `AlertTest.kt` (port `AlertTests.cs`)

**Interfaces:**
- Produces: `data class EveningAlert(title: String, body: String, link: NightLink, nightKey: String, isBestNight: Boolean)`; `class EveningCheck(client, store, text, display, now: () -> Double)` with `suspend fun run(): List<EveningAlert>` (rule's place or current location; refuse on `servedFromCacheAfterError`; tonight then best night; records sent keys only for returned alerts) — the caller posts them; `interface AlertScheduler { fun schedule(atEpochSeconds: Double); fun cancel() }`; `AlertSchedule.nextRun(rule, now: Double, zone: ZoneId): Double` = the next `rule.hour:rule.minute` in the device zone strictly after `now`; `AlertSettingsViewModel(store, scheduler, text)` calling `schedule(nextRun)` on every change while enabled and `cancel()` when disabled.

- [ ] **Step 1: Write failing tests** — ported `AlertTests.cs`, plus `staleCacheNeverAlerts` (Review Focus 2), `alertsOncePerNight` (second `run()` same night → empty), `lateRunStillAlertsWhileWindowOpen` (now = 23:30, window 22:00–02:00 → alert), `lateRunAfterWindowEndsIsSilent`, `nextRunIsTomorrowWhenTimePassed`, `deletedRulePlaceFallsBackToCurrentLocation`.
- [ ] **Step 2–4:** FAIL → port → PASS.
- [ ] **Step 5:** Commit `android: port the evening check`.

### Task 13: `app` module — shell, theme, nights list and strings lookup

**Files:**
- Create: `android/app/build.gradle.kts` (Compose, Material 3, adaptive, lifecycle, `preBuild` depends on `generateStrings`), `app/src/main/AndroidManifest.xml`, `app/.../app/{AstroForecastApplication,MainActivity,AppGraph,ResourceStrings}.kt`, `app/.../app/ui/theme/{Theme,Color,Type}.kt`, `app/.../app/ui/nights/{NightsScreen,NightRow}.kt`, `app/src/main/res/` (icon from `design/icon/` as an adaptive icon, `xml/backup_rules.xml`, `xml/data_extraction_rules.xml`, `raw/keep.xml` keeping `@string/s_*`)
- Test: `app/src/test/.../ResourceStringsTest.kt` (Robolectric only if needed; otherwise test the name function)

**Interfaces:**
- Consumes: Tasks 6, 9, 10.
- Produces: `class AppGraph(context)` holding the single `AppStore` (`filesDir/store`), `ForecastCache` (`cacheDir/forecast`), `OpenMeteoClient`, `Text`; `class ResourceStrings(resources): Strings` looking up `s_<hash>` via `getIdentifier`, falling back to the key; `AstroForecastTheme(content)` with dynamic colour on API 31+ and the rating colours from the Apple app (`RatingDisplay.swift`).

- [ ] **Step 1: Write failing test** `resourceNameMatchesScript`: Kotlin `stringResourceName("Cloud %lld%%")` equals the Python script's name.
- [ ] **Step 2:** `./gradlew :app:testDebugUnitTest` — FAIL. **Step 3:** implement the shell, theme and nights list (top app bar with place picker, Refresh, overflow menu; pull to refresh; rows show date, both ratings, factor, caption; tapping selects). **Step 4:** PASS, and `./gradlew :app:assembleDebug` succeeds.
- [ ] **Step 5:** Install on the emulator (`emulator -avd <api-37 avd> &`, `adb install -r app/build/outputs/apk/debug/*.apk`), set location to London (`adb emu geo fix -0.1276 51.5072`), screenshot: nights list shows seven nights. Commit `android: app shell and nights list`.

### Task 14: Night detail, hourly grid, what's up, adaptive layout

**Files:**
- Create: `app/.../app/ui/night/{NightDetailScreen,HourlyGrid,WhatsUp}.kt`, `app/.../app/ui/AppScaffold.kt` (`ListDetailPaneScaffold`)
- Modify: `MainActivity.kt` (deep-link intent filter for `astroforecast://night`)

**Interfaces:**
- Consumes: `NightDetailViewModel`, `NightLink.parse`.
- Produces: `astroforecast://night?place=…&date=…` opens that place and night (used by Tasks 18–19).

- [ ] **Step 1:** Build the detail screen (scores, windows, limiting factors, moon, dew, disagreement sentence), the grid (horizontally scrolling `LazyRow` of columns with sticky row labels, best-window highlight, `semantics { contentDescription = cell.accessibilityLabel }`), and What's up.
- [ ] **Step 2:** `./gradlew :app:assembleDebug` succeeds.
- [ ] **Step 3: Emulator checks** — phone: tap a night → detail, system back returns; tablet AVD (Pixel Tablet, API 37): list and detail side by side; font scale 1.3 (`adb shell settings put system font_scale 1.3`) still usable; TalkBack reads a grid cell's label; light and dark themes; `adb shell am start -a android.intent.action.VIEW -d 'astroforecast://night?place=<id>&date=<tomorrow>'` opens tomorrow; first run with location denied and no places shows "Add place" and "Open app settings" (Review Focus 3).
- [ ] **Step 4:** Commit `android: night detail, hourly grid and adaptive layout`.

### Task 15: Places, location and adding places

**Files:**
- Create: `app/.../app/ui/places/{PlacesScreen,AddPlaceScreen}.kt`, `app/.../app/location/LocationProvider.kt`

**Interfaces:**
- Produces: `class LocationProvider(context)` with `suspend fun current(): Coordinate?` (coarse, `LocationManager.getCurrentLocation` on API 30+, `getLastKnownLocation`/single update below; 15 s timeout; result rounded to 2 dp before returning), and a reverse-name via Open-Meteo geocoding is **not** used — the name is the localized "Current Location" as on Windows.

- [ ] **Step 1:** Build the places screen (reorder by drag, rename dialog, delete with undo snackbar, Bortle menu) and add-place screen (search field with results, coordinates field).
- [ ] **Step 2:** Request `ACCESS_COARSE_LOCATION` at first launch with the system dialog; denied → the app keeps working.
- [ ] **Step 3:** `assembleDebug`; emulator: add "Paris" by search, add `51°30′26″N 0°7′39″W`, reorder, set Bortle 7 and see the deep-sky score change without a refetch.
- [ ] **Step 4:** Commit `android: places, location and add place`.

### Task 16: Settings and About with credits

**Files:**
- Create: `app/.../app/ui/settings/{SettingsScreen,AboutScreen}.kt`, `app/.../app/Credits.kt`
- Test: `app/src/test/.../CreditsTest.kt`

**Interfaces:**
- Produces: `object Credits { val libraries: List<Credit(name, owner, license, url)> }` listing exactly what `app` ships: Kotlin stdlib, kotlinx.coroutines, kotlinx.serialization (JetBrains, Apache 2.0); AndroidX Core, Activity, Lifecycle, Compose (UI, Foundation, Material 3, Material 3 Adaptive), Navigation, WorkManager, Glance (The Android Open Source Project, Apache 2.0); plus the data credits from the Apple About (Open-Meteo CC BY 4.0, CAMS, GeoNames CC BY 4.0, Meeus).

- [ ] **Step 1: Write failing test** `creditsCoverRuntimeDependencies`: read the `releaseRuntimeClasspath` group list (written by a small Gradle task to `build/generated/deps.txt`) and assert every group (`org.jetbrains.kotlin`, `org.jetbrains.kotlinx`, `androidx.*`) maps to a `Credits` entry.
- [ ] **Step 2–3:** FAIL → build Settings (Material settings list: units, time display, clock, weather model, ignore Moon, evening alert section placeholder for Task 18, language link to the system per-app language page on API 33+) and About (version, the Apple "What it does and how" text, data sources, Open-source libraries, privacy link, source link).
- [ ] **Step 4:** PASS; emulator check in French and German (`adb shell cmd locale set-app-locales org.davemercer.astroforecast.android --locales fr`).
- [ ] **Step 5:** Commit `android: settings and About with credits`.

### Task 17: Observing log and share

**Files:**
- Create: `app/.../app/ui/log/{LogScreen,LogEntryEditor}.kt`, `app/.../app/share/ShareNight.kt`, `app/src/main/res/xml/file_paths.xml`
- Modify: manifest (`FileProvider` authority `org.davemercer.astroforecast.android.share`)

**Interfaces:**
- Produces: `ShareNight.share(context, text: String, image: Bitmap?)` — `ACTION_SEND` with `EXTRA_TEXT` and, when the image exists, `EXTRA_STREAM` from `cacheDir/share/night.png`.

- [ ] **Step 1:** Log list, editor ("New entry" prefilled from the night on screen), accuracy summary.
- [ ] **Step 2:** Share button on the night detail: text always; image by drawing the detail's scores and grid to a `Bitmap` with `GraphicsLayer.toImageBitmap()` (Compose 1.7+). If that isn't reliable within this task, ship text-only and note it in the commit.
- [ ] **Step 3:** Emulator: share into Messages shows text (and image); a log entry survives an app restart.
- [ ] **Step 4:** Commit `android: observing log and share`.

### Task 18: Evening alert worker and notifications

**Files:**
- Create: `app/.../app/alert/{EveningWorker,WorkAlertScheduler,AlertNotifications}.kt`
- Modify: `SettingsScreen.kt` (alert section: toggle, place, score kind, threshold, time, best night, the batching note), manifest (`POST_NOTIFICATIONS`)

**Interfaces:**
- Consumes: `EveningCheck`, `AlertScheduler`, `AlertSchedule.nextRun`, `NightLink`.
- Produces: `WorkAlertScheduler(context): AlertScheduler` enqueuing unique one-time work `"evening-check"` (`ExistingWorkPolicy.REPLACE`, `NetworkType.CONNECTED`, initial delay to `nextRun`); `EveningWorker` runs `EveningCheck.run()`, posts each alert on channel `"evening"` with a tap `PendingIntent` to the `NightLink` URI, then reschedules itself; app start and settings changes resync the schedule.

- [ ] **Step 1:** Implement; turning the alert on asks for notification permission on API 33+ and turns the toggle back off if refused.
- [ ] **Step 2:** `assembleDebug`; emulator: set the alert time 2 minutes ahead with threshold Bad, then force the job with `adb shell cmd jobscheduler run -f org.davemercer.astroforecast.android <job id>` (from `adb shell dumpsys jobscheduler`) — a notification appears; tapping opens tonight; running again posts nothing.
- [ ] **Step 3:** Commit `android: evening alert`.

### Task 19: Home Screen widgets

**Files:**
- Create: `app/.../app/widget/{TonightWidget,NightsWidget,WidgetReceivers,WidgetConfigActivity,WidgetRefreshWorker,WidgetData}.kt`, `res/xml/{tonight_widget_info,nights_widget_info}.xml`

**Interfaces:**
- Consumes: `WidgetPlace.resolve`, `WidgetSchedule.reloadDates`, `ForecastCache`/`OpenMeteoClient` (cache-first), `NightLink`.
- Produces: small widget (2×2: place, tonight's two ratings with colours) and medium (4×2: tonight plus next two nights); config activity choosing "Same as app" or a saved place (stored per `appWidgetId` in Glance state); `WidgetRefreshWorker` periodic (2 h) plus a one-off after each app load; tap opens the night.

- [ ] **Step 1:** Implement both widgets and the config activity.
- [ ] **Step 2:** `assembleDebug`; emulator: add both widgets, choose a fixed place and "Same as app", switch places in the app → "Same as app" follows; delete the fixed place → widget shows "Same as app"'s place (Review Focus 5); tap opens the night.
- [ ] **Step 3:** Commit `android: Home Screen widgets`.

### Task 20: Signing, release build, CI, docs and screenshots

**Files:**
- Modify: `android/app/build.gradle.kts` (release `signingConfig` from the four `af*` properties; clear `GradleException` naming `~/.gradle/gradle.properties` when missing; `isMinifyEnabled = true` with R8 keep rules for kotlinx.serialization; output `AstroForecast-<versionName>.apk`)
- Create: `.github/workflows/android.yml`, `android/CHECKLIST.md`, `docs/images/android-{nights,night,settings}.png`
- Modify: `README.md` (Android section after Windows: what it has and lacks, how to install the APK, the Play Protect step; Building › Android; Project layout; Credits gains the libraries), `PRIVACY.md` (Android section per spec), `CLAUDE.md` (Android commands, `android/` architecture line, the parity rule now "C# and Kotlin", screenshot rule for Android)

- [ ] **Step 1:** Generate the keystore once: `keytool -genkeypair -v -keystore ~/.android/astroforecast-release.jks -alias astroforecast -keyalg RSA -keysize 4096 -validity 10000 -dname "CN=Astro Forecast"`; write the four properties to `~/.gradle/gradle.properties` (passwords generated with `openssl rand -base64 24`). Tell the owner where both are and to back them up.
- [ ] **Step 2:** `cd android && ./gradlew test lint assembleRelease`; verify `apksigner verify --print-certs app/build/outputs/apk/release/AstroForecast-1.0.apk` shows v2/v3 and the CN; install the release APK over a debug-free emulator and run the main flows once (R8 hasn't broken serialization).
- [ ] **Step 3:** CI `android.yml`: on push/PR touching `android/**`, `windows/Parity/**`, `AstroForecast/Localizable.xcstrings`, `scripts/xcstrings-to-android.py`; `ubuntu-latest`; plain-git checkout copied from `windows.yml`; Temurin 21; `python3 scripts/xcstrings-to-android.py … --check-sources android`; `./gradlew test lint assembleDebug`; upload the debug APK. Push the branch and read the run with `gh run watch`.
- [ ] **Step 4:** Screenshots from the phone emulator: London, en-GB, 24-hour, dark mode; nights list, night detail, settings.
- [ ] **Step 5:** Write `android/CHECKLIST.md` (install from APK incl. unknown-apps and Play Protect, first-run location, alert firing at the set time, widgets, share, per-app language, update over a previous install).
- [ ] **Step 6:** Commit `android: release signing, CI, docs and screenshots`.
