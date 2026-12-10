# AstroForecast v1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An iPhone app giving a 7-night, hour-by-hour astronomy forecast (planetary and deep-sky scores) for the current location and saved places, with optional evening notifications, localized into 5 languages.

**Architecture:** All fetching, astronomy, seeing/transparency/score logic and night assembly live in `AstroForecastKit`, a Foundation-only Swift package tested with `swift test` on macOS. The SwiftUI iOS app (`AstroForecast`, defined by XcodeGen `project.yml`) owns location, persistence, notifications, background refresh and UI.

**Tech Stack:** Swift 6 (strict concurrency), SwiftUI, Observation (`@Observable`), Swift Testing (`import Testing`), XcodeGen, Open-Meteo REST APIs, CoreLocation, UserNotifications, BackgroundTasks, String Catalogs.

**Spec:** `docs/superpowers/specs/2026-12-09-astroforecast-design.md`

## Global Constraints

- iOS 17.0 deployment target. Package platforms: `.iOS(.v17), .macOS(.v14), .watchOS(.v10)`.
- `AstroForecastKit` imports **Foundation only**: never UIKit, SwiftUI, CoreLocation, UserNotifications or BackgroundTasks. Use `#if canImport(FoundationNetworking) import FoundationNetworking #endif` where `URLSession` is used.
- No third-party dependencies. Astronomy is our own code (Meeus algorithms).
- Data from Open-Meteo only: `https://api.open-meteo.com/v1/forecast`, `https://air-quality-api.open-meteo.com/v1/air-quality`, `https://geocoding-api.open-meteo.com/v1/search`. Always request `timeformat=unixtime` and `wind_speed_unit=ms`.
- Cache: refetch only if the cache is older than **3600 s**. Manual refresh is ignored if the cache is younger than **600 s**.
- Ratings are 1–5: Bad / Poor / Fair / Good / Excellent.
- Times are shown in the **place's** time zone (`TimeZone(identifier:)` from the Open-Meteo `timezone` field). Show the zone abbreviation when it differs from the device's.
- Localizations: `en` (base), `fr`, `de`, `nl`, `pt-BR`, `es`. All user-facing strings go in `AstroForecast/Localizable.xcstrings`. Dates, numbers and units go through Foundation formatters.
- About screen must show: "Weather data by Open-Meteo.com" linked to `https://open-meteo.com/`, licensed CC BY 4.0, plus the MIT license and `https://github.com/dewmercer/AstroForecast`.
- Notifications are **off by default**. Location permission is **When In Use** only.
- Bundle id `io.github.dewmercer.AstroForecast`. Background task id `io.github.dewmercer.AstroForecast.refresh`.
- `AstroForecast.xcodeproj` is generated. Commit `project.yml` and git-ignore `*.xcodeproj`.

## Review Focus

1. **Coordinates typed with decimal commas** (fr/de/nl/pt/es users type `48,8566 2,3522` or `48,8566; 2,3522`) must parse. Input out of range (lat 91) must be rejected, not clamped. → Task 2 tests.
2. **A forecast window crossing a DST change** in the place's zone (New York 2026-11-01, Paris 2026-10-25) must keep night boundaries at local noon and hours labeled with correct local times. → Task 6 tests.
3. **Open-Meteo `null`s** (pressure levels missing for some hours, trailing hours null at the end of the range) must not crash or zero-out scores. Such hours are skipped or degraded. → Task 3 tests.
4. **First launch offline / no cache** must produce a visible error state with retry, and **offline with cache** must show the cached forecast with its age. → Task 5 and Task 11 tests.
5. **Location denied and no saved places** must show an empty state pointing to "Add a place", not an endless spinner. → Task 11 tests.

---

## File Structure

```
project.yml                                   XcodeGen definition (app + unit test targets)
AstroForecastKit/
  Package.swift
  Sources/AstroForecastKit/
    Models/        Coordinate.swift, Place.swift, Rating.swift
    Input/         CoordinateParser.swift
    OpenMeteo/     WeatherForecast.swift, ForecastRequest.swift, AirQuality.swift,
                   Geocoding.swift, OpenMeteoClient.swift, ForecastCache.swift
    Astronomy/     AstroMath.swift, Solar.swift, Lunar.swift, NightCalendar.swift
    Seeing/        SeeingModel.swift, TransparencyModel.swift, DewModel.swift, Scoring.swift
    Forecast/      ForecastModels.swift, BestWindow.swift, ForecastBuilder.swift
    Notifications/ NotificationDecider.swift
  Tests/AstroForecastKitTests/  (one test file per source file, plus Fixtures/)
AstroForecast/
  App/        AstroForecastApp.swift, AppModel.swift, BackgroundRefresh.swift
  Places/     PlaceStore.swift, LocationProvider.swift, PlacesView.swift, AddPlaceView.swift
  Forecast/   ForecastViewModel.swift, ForecastView.swift, NightRow.swift,
              NightDetailView.swift, LimitingFactorText.swift
  Settings/   Settings.swift, SettingsView.swift, AboutView.swift, Formatters.swift
  Notifications/ NotificationScheduler.swift
  Localizable.xcstrings, Info.plist (generated via project.yml), Assets.xcassets
AstroForecastTests/ PlaceStoreTests.swift, ForecastViewModelTests.swift, ...
docs/seeing-algorithm.md
```

---

### Task 1: Package skeleton and core models

**Files:**
- Create: `AstroForecastKit/Package.swift`, `Sources/AstroForecastKit/Models/{Coordinate,Place,Rating}.swift`
- Test: `AstroForecastKit/Tests/AstroForecastKitTests/ModelsTests.swift`
- Modify: `.gitignore` (add `*.xcodeproj`, `.build/`, `.swiftpm/`)

**Interfaces:**
- Produces:
  - `public struct Coordinate: Codable, Hashable, Sendable { public let latitude: Double; public let longitude: Double; public init?(latitude: Double, longitude: Double) }`: returns nil if lat ∉ [-90, 90] or lon ∉ [-180, 180]. `public func rounded(toPlaces: Int) -> Coordinate`.
  - `public struct Place: Codable, Identifiable, Hashable, Sendable { public var id: UUID; public var name: String; public var coordinate: Coordinate; public var isCurrentLocation: Bool }`
  - `public enum Rating: Int, Codable, Comparable, CaseIterable, Sendable { case bad = 1, poor, fair, good, excellent }` with `public init(clamping value: Double)` (rounds half up, clamps to 1...5) and `public static func - (r: Rating, n: Int) -> Rating` / `+` (both clamped).

- [ ] **Step 1: Write failing tests:** `coordinateRejectsOutOfRange` (`Coordinate(latitude: 91, longitude: 0) == nil`, `Coordinate(latitude: 0, longitude: -180.5) == nil`), `coordinateRoundsTo1km` (`Coordinate(51.50735, -0.12776)!.rounded(toPlaces: 2) == Coordinate(51.51, -0.13)`), `ratingClamping` (`Rating(clamping: 0.2) == .bad`, `Rating(clamping: 3.5) == .good`, `Rating(clamping: 9) == .excellent`, `Rating.good - 5 == .bad`, `Rating.good + 3 == .excellent`).
- [ ] **Step 2: Run** `cd AstroForecastKit && swift test`. Expected: build failure (types missing).
- [ ] **Step 3: Implement** Package.swift (tools 6.0, one library and one test target, `resources: [.copy("Fixtures")]` on the test target) and the three model files.
- [ ] **Step 4: Run** `swift test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(kit): package skeleton and core models`

### Task 2: Coordinate parser

**Files:** Create `Input/CoordinateParser.swift`. Test `CoordinateParserTests.swift`.

**Interfaces:**
- Consumes: `Coordinate`
- Produces: `public enum CoordinateParser { public static func parse(_ text: String) -> Coordinate? }`

Accepted forms: decimal pairs separated by `,` `;` or whitespace, decimal comma (when the separator is `;` or whitespace, or when there are exactly 3 commas), signed or hemisphere letters (N/S/E/W, also before the number), DMS with `°`, `'`/`′`, `"`/`″`, and DM (degrees + decimal minutes).

- [ ] **Step 1: Write failing tests** (parameterized `@Test(arguments:)`), each expecting lat/lon within 1e-4:
  - `"51.5074, -0.1278"` → (51.5074, -0.1278)
  - `"51.5074 -0.1278"` → same
  - `"48,8566; 2,3522"` → (48.8566, 2.3522)
  - `"48,8566 2,3522"` → same
  - `"48,8566, 2,3522"` → same
  - `"33.8688 S, 151.2093 E"` → (-33.8688, 151.2093)
  - `"N 40° 26.767' W 79° 58.933'"` → (40.44612, -79.98222)
  - `"51°30'26\"N 0°7'39\"W"` → (51.50722, -0.1275)
  - `"40°26′46″N 79°58′56″W"` → (40.44611, -79.98222)
  - Rejected (`nil`): `"91, 0"`, `"0, 181"`, `"Paris"`, `""`, `"51.5"`, `"51°70'N 0°W"` (minutes ≥ 60)
- [ ] **Step 2: Run** `swift test --filter CoordinateParserTests`. Expected: FAIL.
- [ ] **Step 3: Implement.** Normalize the prime symbols, tokenize with a regex over numbers, degree/minute/second marks and hemisphere letters, and split into exactly two components. Validate through `Coordinate.init?`.
- [ ] **Step 4: Run** the same filter. Expected: PASS.
- [ ] **Step 5: Commit** `feat(kit): coordinate parser for decimal and DMS input`

### Task 3: Forecast request and decoding

**Files:** Create `OpenMeteo/WeatherForecast.swift`, `OpenMeteo/ForecastRequest.swift`, `Tests/.../Fixtures/forecast-london.json`, `Fixtures/forecast-nulls.json`. Test `ForecastDecodingTests.swift`.

**Interfaces:**
- Produces:
  - `public enum PressureLevel: Int, CaseIterable, Sendable, Codable { case hPa1000 = 1000, hPa925 = 925, hPa850 = 850, hPa700 = 700, hPa500 = 500, hPa300 = 300, hPa250 = 250, hPa200 = 200 }`
  - `public struct LevelData: Sendable, Codable, Equatable { windSpeed: Double /*m/s*/; windDirection: Double /*deg*/; temperature: Double /*°C*/; relativeHumidity: Double /*%*/; geopotentialHeight: Double /*m*/ }`
  - `public struct WeatherHour: Sendable, Codable, Equatable { time: Date; temperature: Double; dewPoint: Double; relativeHumidity: Double; windSpeed10m: Double; windGusts10m: Double; visibility: Double?; cloudCover: Double; cloudCoverLow: Double; cloudCoverMid: Double; cloudCoverHigh: Double; levels: [PressureLevel: LevelData] }`
  - `public struct WeatherForecast: Sendable, Codable, Equatable { timeZone: TimeZone; hours: [WeatherHour] }`
  - `public enum ForecastRequest { public static func url(for: Coordinate) -> URL }`
  - `public enum OpenMeteoDecoder { public static func forecast(from: Data) throws -> WeatherForecast }`

Request: `latitude`, `longitude`, `timezone=auto`, `forecast_days=8`, `timeformat=unixtime`, `wind_speed_unit=ms`, `hourly=` the surface and cloud variables from spec 8.1 plus `wind_speed_{L}hPa,wind_direction_{L}hPa,temperature_{L}hPa,relative_humidity_{L}hPa,geopotential_height_{L}hPa` for every `PressureLevel`.

Null handling: an hour with null `temperature_2m`, `dew_point_2m` or `cloud_cover` is dropped. Other null surface values become `visibility = nil` or `0` for winds and layer cloud. A level with any null field is omitted from `levels`.

- [ ] **Step 1: Record fixture.** Implement `ForecastRequest.url(for:)` first, print it in a scratch test for London (51.51, -0.13), then `curl -s "<that URL>" > Tests/AstroForecastKitTests/Fixtures/forecast-london.json`. Hand-write `forecast-nulls.json`: 3 hours, where hour 2 has null `temperature_2m` and hour 3 has null `wind_speed_250hPa`.
- [ ] **Step 2: Write failing tests:**
  - `urlContainsRequiredParameters`: the query contains `timezone=auto`, `forecast_days=8`, `timeformat=unixtime`, `wind_speed_unit=ms`, and `wind_speed_250hPa`.
  - `decodesLondonFixture`: `timeZone.identifier == "Europe/London"`, `hours.count >= 180`, the first hour has all 8 levels, and `hours` is strictly increasing in time.
  - `dropsHoursWithNullCoreValues`: the nulls fixture gives 2 hours.
  - `omitsLevelWithNulls`: the last decoded hour has no `.hPa250` key but has `.hPa200`.
- [ ] **Step 3: Run** `swift test --filter ForecastDecodingTests`. Expected: FAIL.
- [ ] **Step 4: Implement.** Decode the parallel arrays with a `Decodable` that uses dynamic `CodingKey`s for the level variables.
- [ ] **Step 5: Run** the filter. Expected: PASS.
- [ ] **Step 6: Commit** `feat(kit): Open-Meteo forecast request and decoding`

### Task 4: Air quality and geocoding

**Files:** Create `OpenMeteo/AirQuality.swift`, `OpenMeteo/Geocoding.swift`, `Fixtures/air-quality-london.json`, `Fixtures/geocoding-paris-fr.json`. Test `AirQualityTests.swift`, `GeocodingTests.swift`.

**Interfaces:**
- Produces:
  - `public enum AirQualityRequest { static func url(for: Coordinate) -> URL }`: `hourly=aerosol_optical_depth`, `forecast_days=5`, `timeformat=unixtime`, `timezone=auto`.
  - `public enum AirQualityDecoder { static func aerosolOpticalDepth(from: Data) throws -> [Date: Double] }` (nulls skipped)
  - `public struct GeocodingResult: Sendable, Equatable, Identifiable { id: Int; name: String; admin1: String?; country: String?; coordinate: Coordinate; public var displayName: String /* "name, admin1, country", nils skipped */ }`
  - `public enum GeocodingRequest { static func url(query: String, languageCode: String) -> URL }`: `name=`, `count=10`, `language=`, `format=json`.
  - `public enum GeocodingDecoder { static func results(from: Data) throws -> [GeocodingResult] }`: a missing `results` key gives `[]`.

- [ ] **Step 1: Record fixtures** with curl (air quality for London, geocoding `name=Paris&language=fr`). Add a hand-written `geocoding-empty.json` = `{"generationtime_ms":0.1}`.
- [ ] **Step 2: Write failing tests:** `decodesAOD` (non-empty and every value ≥ 0), `geocodingParisFrench` (first result's `country == "France"` and `displayName` contains `"Paris"`), `geocodingEmptyIsEmptyArray`, `geocodingURLEncodesQuery` (`"São Paulo"` is percent-encoded and `language=pt` is present).
- [ ] **Step 3: Run** `swift test --filter "AirQualityTests|GeocodingTests"`. Expected: FAIL.
- [ ] **Step 4: Implement.**
- [ ] **Step 5: Run** the filter. Expected: PASS.
- [ ] **Step 6: Commit** `feat(kit): air quality and geocoding endpoints`

### Task 5: Client and cache

**Files:** Create `OpenMeteo/ForecastCache.swift`, `OpenMeteo/OpenMeteoClient.swift`. Test `OpenMeteoClientTests.swift`.

**Interfaces:**
- Consumes: Tasks 3–4 requests and decoders.
- Produces:
  - `public protocol HTTPFetching: Sendable { func data(from url: URL) async throws -> Data }` and `public struct URLSessionFetcher: HTTPFetching` (non-2xx → `OpenMeteoError.http(status)`).
  - `public enum OpenMeteoError: Error, Equatable { case http(Int), decoding, offlineNoCache }`
  - `public struct ForecastBundle: Codable, Sendable, Equatable { weather: WeatherForecast; aerosol: [Date: Double]; fetchedAt: Date }`
  - `public struct ForecastResult: Sendable { bundle: ForecastBundle; servedFromCacheAfterError: Bool }`
  - `public final class ForecastCache: Sendable { init(directory: URL); func load(for: Coordinate) -> ForecastBundle?; func save(_: ForecastBundle, for: Coordinate) throws }`: file name keyed on the coordinate rounded to 2 places.
  - `public actor OpenMeteoClient { init(fetcher: HTTPFetching, cache: ForecastCache, now: @escaping @Sendable () -> Date = Date.init); func forecast(for: Coordinate, forceRefresh: Bool) async throws -> ForecastResult; func search(_ query: String, languageCode: String) async throws -> [GeocodingResult] }`

Policy: return the cache without fetching when its age < 3600 s (or when `forceRefresh` is set and age < 600 s). Otherwise fetch forecast and air quality concurrently. An air-quality failure gives `aerosol = [:]`, not an error. A forecast fetch failure with a cache present gives the cache with `servedFromCacheAfterError = true`. With no cache it throws `.offlineNoCache`.

- [ ] **Step 1: Write failing tests** with a `StubFetcher` (returns fixture data per host, can be set to throw, and counts calls), a temp-dir cache and an injectable `now`:
  - `freshCacheSkipsNetwork` (age 30 min → 0 calls)
  - `staleCacheRefetches` (age 61 min → 2 calls, new `fetchedAt`)
  - `forceRefreshThrottled` (age 5 min with force → 0 calls; age 11 min with force → 2 calls)
  - `airQualityFailureIsNonFatal`
  - `offlineWithCacheServesCache` (flag true)
  - `offlineWithoutCacheThrows` (`.offlineNoCache`)
- [ ] **Step 2: Run** `swift test --filter OpenMeteoClientTests`. Expected: FAIL.
- [ ] **Step 3: Implement.** Store the cache as JSON (`JSONEncoder`, `.secondsSince1970` dates).
- [ ] **Step 4: Run** the filter. Expected: PASS.
- [ ] **Step 5: Commit** `feat(kit): Open-Meteo client with caching policy`

### Task 6: Astronomy (sun, moon, nights)

**Files:** Create `Astronomy/AstroMath.swift`, `Astronomy/Solar.swift`, `Astronomy/Lunar.swift`, `Astronomy/NightCalendar.swift`. Test `SolarTests.swift`, `LunarTests.swift`, `NightCalendarTests.swift`.

**Interfaces:**
- Produces:
  - `public struct Equatorial: Sendable { rightAscension: Double; declination: Double }` (degrees)
  - `public enum AstroMath { static func julianDay(_: Date) -> Double; static func horizontal(_: Equatorial, at: Date, coordinate: Coordinate) -> Double /* altitude deg */ }`
  - `public enum Solar { static func equatorial(julianDay: Double) -> Equatorial; static func altitude(at: Date, coordinate: Coordinate) -> Double }`: Meeus ch. 25 low precision.
  - `public enum Lunar { static func equatorial(julianDay: Double) -> Equatorial; static func altitude(at: Date, coordinate: Coordinate) -> Double; static func illumination(at: Date) -> Double /* 0...1 */ }`: Meeus ch. 47 (main periodic terms, at least the 20 largest in Σl and Σb), ch. 48 for illumination.
  - `public enum Darkness: Sendable, Equatable { case astronomical, nautical, none }`
  - `public struct NightWindow: Sendable, Equatable { eveningDate: DateComponents /* y,m,d in place tz */; start: Date /* local noon D */; end: Date /* local noon D+1 */; timeZone: TimeZone; darkness: Darkness; darkInterval: DateInterval? /* sun < -18, or < -12 if darkness == .nautical */; darkHours: [Date] /* top-of-hour instants in [start,end) with sun altitude < 0 */ }`
  - `public enum NightCalendar { static func nights(containing now: Date, count: Int, timeZone: TimeZone, coordinate: Coordinate) -> [NightWindow] }`: the first night is the noon-to-noon block containing `now`.

Find crossings by sampling at 10-minute steps and bisecting to 1 minute. `darkInterval` is the span from the first to the last sample below the threshold.

- [ ] **Step 1: Write failing tests** (from Meeus' worked examples, so the expected values are authoritative):
  - `sunMeeus25a`: JD 2448908.5 (1992-10-13 0h TD) gives RA 198.38083° ± 0.01, dec −7.78507° ± 0.01.
  - `moonMeeus47a`: JD 2448724.5 (1992-04-12 0h TD) gives RA 134.688470° ± 0.05, dec 13.768368° ± 0.05.
  - `moonIlluminationMeeus48a`: same date gives 0.6786 ± 0.005.
  - `julianDayEpoch`: 2000-01-01 12:00 UTC gives 2451545.0.
- [ ] **Step 2: Write failing NightCalendar tests:**
  - `londonMidsummerHasNoAstronomicalNight`: London (51.51, −0.13), Europe/London, `now` = 2026-06-21 15:00 local gives night 0 `darkness == .nautical`.
  - `tromsoMidnightSun`: (69.65, 18.96), Europe/Oslo, 2026-06-21 gives `.none`, `darkHours.isEmpty`, `darkInterval == nil`.
  - `tromsoPolarNight`: 2026-12-21 gives `.astronomical` and `darkHours.count == 24`.
  - `dstFallBackNewYork`: (40.71, −74.01), America/New_York, `now` = 2026-10-31 15:00 local, count 2. Night 1 (`eveningDate` 2026-11-01) has `end − start == 24h`, and `start` is 12:00 local on Nov 1. Night 0 `end.timeIntervalSince(start) == 25h`.
  - `dstSpringParis`: Europe/Paris, `now` = 2026-03-28 15:00. Night 0 spans 23h, and `eveningDate.day == 28`.
  - `afterMidnightBelongsToPreviousEvening`: `now` = 2026-12-10 02:00 London gives night 0 `eveningDate.day == 9`.
  - `sevenNights`: count 7 gives 7 windows, each starting where the previous one ended.
- [ ] **Step 3: Run** `swift test --filter "SolarTests|LunarTests|NightCalendarTests"`. Expected: FAIL.
- [ ] **Step 4: Implement** AstroMath and Solar, then Lunar, then NightCalendar. Use `Calendar` with `timeZone` set for noon boundaries. ΔT can be ignored (UT ≈ TD); the tolerances allow for it.
- [ ] **Step 5: Run** the filter. Expected: PASS.
- [ ] **Step 6: Commit** `feat(kit): sun/moon positions and night windows`

### Task 7: Seeing model

**Files:** Create `Seeing/SeeingModel.swift`, `docs/seeing-algorithm.md`. Test `SeeingModelTests.swift`.

**Interfaces:**
- Consumes: `WeatherHour`, `PressureLevel`, `Rating`
- Produces:
  - `public struct SeeingEstimate: Sendable, Equatable { rating: Rating; arcseconds: ClosedRange<Double>; jetStreamSpeed: Double?; maxShear: Double? /* m/s per km */ }`
  - `public enum SeeingModel { static let version = 1; static func estimate(_ hour: WeatherHour, previous: WeatherHour?) -> SeeingEstimate }`

v1 algorithm (starting coefficients, recorded in `docs/seeing-algorithm.md` with the rationale):
```
jet      = max wind speed over 300/250/200 hPa present (nil if none)
shear_i  = |vector ΔV| between adjacent present levels from 850 up to 200 / Δheight_km
lapse_i  = −ΔT / Δheight_km (K/km) for the same pair
weighted = shear_i × (lapse_i < 4 ? 1.25 : 1.0)      // stable layers turn shear into turbulence
maxShear = max weighted
penalty  = clamp((jet − 20)/15, 0, 2.5)
         + clamp((maxShear − 3)/4, 0, 1.5)
         + clamp((windGusts10m − 5)/5, 0, 1.0)
         + (previous != nil && previous.temperature − temperature > 2 ? 0.5 : 0)
rating   = Rating(clamping: 5 − penalty)
arcsec   = excellent <1 (0.5...1.0), good 1.0...1.5, fair 1.5...2.5, poor 2.5...4.0, bad 4.0...6.0
```
If no levels above 850 are present, skip the jet and shear terms and cap the rating at `.fair`.

- [ ] **Step 1: Write failing tests** using a `WeatherHour.fixture(jet:shearProfile:gusts:)` helper in the test target:
  - `calmStableIsExcellent`: jet 10, all levels 5 m/s same direction, gusts 2 → `.excellent`.
  - `strongJetIsPoorOrWorse`: jet 55, otherwise calm → `rating <= .poor`.
  - `jetMonotonic`: for jet in stride(10...70, by 5), the rating never improves as jet increases.
  - `shearMonotonic`: same for a growing 500→300 hPa difference.
  - `gustsMonotonic`.
  - `missingUpperLevelsCapsAtFair`: only 1000/925/850 present → `rating <= .fair` and `jetStreamSpeed == nil`.
  - `arcsecondsMatchRating`: `.good` → `1.0...1.5`.
- [ ] **Step 2: Run** `swift test --filter SeeingModelTests`. Expected: FAIL.
- [ ] **Step 3: Implement** the model and write `docs/seeing-algorithm.md` (inputs, formula, coefficients, version, known limitations, and a "Spot checks" section left empty until Task 15).
- [ ] **Step 4: Run** the filter. Expected: PASS.
- [ ] **Step 5: Commit** `feat(kit): seeing model v1`

### Task 8: Transparency, dew and scoring

**Files:** Create `Seeing/TransparencyModel.swift`, `Seeing/DewModel.swift`, `Seeing/Scoring.swift`. Test `TransparencyTests.swift`, `DewTests.swift`, `ScoringTests.swift`.

**Interfaces:**
- Consumes: `WeatherHour`, `SeeingEstimate`, `Rating`
- Produces:
  - `public enum TransparencyModel { static func rating(_: WeatherHour, aerosolOpticalDepth: Double?) -> Rating }`
    `penalty = clamp((meanRH(850,700,500 present) − 40)/25, 0, 2) + clamp(cloudCoverHigh/40, 0, 1.5) + (aod.map { clamp(($0 − 0.1)/0.15, 0, 1.5) } ?? 0) + ((visibility ?? .infinity) < 10_000 ? 0.5 : 0)`. Rating = `Rating(clamping: 5 − penalty)`.
  - `public enum DewModel { static func isRisk(_: WeatherHour) -> Bool }`: `temperature − dewPoint <= 2.5 && windSpeed10m < 3`.
  - `public enum LimitingFactor: Sendable, Equatable { case cloud(percent: Int), seeing, jetStream(metersPerSecond: Int), transparency, twilight, moon(illuminationPercent: Int), none }`
  - `public struct Score: Sendable, Equatable { rating: Rating; limitingFactor: LimitingFactor }`
  - `public enum Scoring`:
    - `static func cloudCap(_ totalCloud: Double) -> Rating`: ≥80 → bad, ≥50 → poor, ≥25 → fair, else excellent.
    - `static func darkness(sunAltitude: Double, moonAltitude: Double, moonIllumination: Double) -> (Rating, LimitingFactor)`: sun ≥ −6 → (bad, twilight), ≥ −12 → (poor, twilight), ≥ −18 → (fair, twilight), else excellent. If moon altitude > 0, subtract `Int((illumination × 4).rounded())` and the factor becomes `.moon` when that subtraction lowers the rating below the twilight value.
    - `static func planetary(cloud: Double, seeing: SeeingEstimate, transparency: Rating) -> Score`: rating = min(cloudCap, seeing.rating, transparency + 1). The limiting factor is whichever term is lowest (ties: cloud > seeing > transparency). Seeing is reported as `.jetStream` when `jetStreamSpeed ≥ 35`.
    - `static func deepSky(cloud: Double, transparency: Rating, darkness: (Rating, LimitingFactor)) -> Score`: rating = min(cloudCap, transparency, darkness.0). Ties go cloud > darkness > transparency. If every term is excellent, the factor is `.none`.

- [ ] **Step 1: Write failing tests:**
  - Transparency: `dryClearIsExcellent` (RH 20, high cloud 0, AOD 0.05 → excellent), `humidHazyIsPoor` (RH 85, AOD 0.4 → ≤ poor), `missingAODIgnored`.
  - Dew: `dewRiskWhenSpreadSmallAndCalm` (10/8.5 °C, wind 1 → true), `noDewRiskWhenWindy` (wind 5 → false).
  - Scoring: `heavyCloudCapsBoth` (cloud 90 → both bad, factor `.cloud(percent: 90)`), `brightMoonLimitsDeepSky` (sun −30, moon alt 20, illum 0.78 → deepSky `.poor`, factor `.moon(illuminationPercent: 78)`), `moonBelowHorizonIgnored`, `planetaryLimitedByJet` (seeing poor with jet 50 → factor `.jetStream(metersPerSecond: 50)`), `twilightLimitsDeepSky` (sun −10 → poor, `.twilight`), `planetaryIgnoresMoon`.
- [ ] **Step 2: Run** `swift test --filter "TransparencyTests|DewTests|ScoringTests"`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the filter. Expected: PASS.
- [ ] **Step 5: Commit** `feat(kit): transparency, dew risk and scores`

### Task 9: Forecast assembly and best window

**Files:** Create `Forecast/ForecastModels.swift`, `Forecast/BestWindow.swift`, `Forecast/ForecastBuilder.swift`. Test `BestWindowTests.swift`, `ForecastBuilderTests.swift`.

**Interfaces:**
- Consumes: everything in Tasks 3–8.
- Produces:
  - `public struct HourForecast: Sendable, Equatable, Identifiable { id: Date { time }; time: Date; weather: WeatherHour; seeing: SeeingEstimate; transparency: Rating; dewRisk: Bool; sunAltitude: Double; moonAltitude: Double; moonIllumination: Double; planetary: Score; deepSky: Score }`
  - `public enum Confidence: Sendable { case normal, low }`
  - `public struct NightScore: Sendable, Equatable { rating: Rating; window: DateInterval?; limitingFactor: LimitingFactor }`
  - `public struct NightForecast: Sendable, Equatable, Identifiable { id: Date { window.start }; window: NightWindow; hours: [HourForecast] /* darkHours with data */; planetary: NightScore; deepSky: NightScore; confidence: Confidence; seeingConfidence: Confidence; moonIlluminationAtMidnight: Double }`
  - `public enum BestWindow { static func find(_ hours: [(time: Date, rating: Rating)]) -> (rating: Rating, interval: DateInterval)? }`
  - `public enum ForecastBuilder { static func build(_ bundle: ForecastBundle, coordinate: Coordinate, now: Date, nightCount: Int = 7) -> [NightForecast] }`

BestWindow algorithm: for r from `.excellent` down to `.bad`, find runs of consecutive hours (1 h apart) with rating ≥ r. The first r with a run of ≥ 2 hours wins: take the longest such run (earliest on a tie). If no r has a 2-hour run, use the best single hour. The interval runs from the first hour's start to the last hour's start + 1 h. Empty input → nil.

Builder: hours before `now` minus 1 h are dropped. A night with no hours gets `NightScore(rating: .bad, window: nil, limitingFactor: .none)`. When `window.darkness == .none`, the deep-sky score is `.bad` with `.twilight`. Confidence: `confidence = index < 3 ? .normal : .low` and `seeingConfidence = index < 2 ? .normal : .low`. The night's limiting factor is the most frequent factor among the window's hours.

- [ ] **Step 1: Write failing tests:**
  - BestWindow: `prefersTwoHourRunOverSinglePeak` ([3,5,3,4,4,4,2] → rating 4, hours 3–5), `longestRunWins`, `earliestOnTie`, `singleHourFallback` ([2,4,2] → rating 4, 1 h), `emptyIsNil`.
  - Builder (London fixture, `now` = the first hour of the fixture + 15 h): `buildsSevenNights`, `hoursAreDarkHoursOnly` (every hour's `sunAltitude < 0`), `confidenceBands` (nights 0–2 normal, 3–6 low; seeing low from night 2), `nightRatingEqualsBestWindowRating`.
  - `midnightSunNightIsBadForDeepSky`: synthetic Tromsø bundle in June → deepSky `.bad`, factor `.twilight`.
- [ ] **Step 2: Run** `swift test --filter "BestWindowTests|ForecastBuilderTests"`. Expected: FAIL.
- [ ] **Step 3: Implement.** Look up aerosol by exact hour `Date` and pass nil when missing.
- [ ] **Step 4: Run** `swift test` (whole package). Expected: all PASS.
- [ ] **Step 5: Commit** `feat(kit): night forecasts and best window`

### Task 10: Notification decision (Kit)

**Files:** Create `Notifications/NotificationDecider.swift`. Test `NotificationDeciderTests.swift`.

**Interfaces:**
- Consumes: `NightForecast`, `Rating`
- Produces:
  - `public enum ScoreKind: String, Codable, Sendable, CaseIterable { case planetary, deepSky, either }`
  - `public struct NotificationRule: Codable, Sendable, Equatable { var enabled = false; var placeID: UUID? = nil /* nil = current location */; var scoreKind: ScoreKind = .either; var threshold: Rating = .good; var hour = 16; var minute = 0 }`
  - `public struct NotificationDecision: Sendable, Equatable { kind: ScoreKind /* .planetary or .deepSky */; rating: Rating; window: DateInterval; nightKey: String }`
  - `public enum NotificationDecider { static func decide(tonight: NightForecast, placeID: UUID, rule: NotificationRule, alreadySent: Set<String>) -> NotificationDecision? }`

Rule: disabled → nil. A candidate score needs rating ≥ threshold **and** `window.duration ≥ 7200`. For `.either`, prefer the higher rating, with planetary winning ties. `nightKey = "\(placeID)-\(yyyy-MM-dd of eveningDate)"`. A key in `alreadySent` → nil.

- [ ] **Step 1: Write failing tests:** `disabledReturnsNil`, `belowThresholdNil`, `oneHourWindowNil`, `twoHourGoodWindowFires`, `eitherPicksHigher`, `alreadySentSuppresses`, `preDawnWindowStillFires` (window 01:00–04:00 → non-nil, window preserved).
- [ ] **Step 2: Run** `swift test --filter NotificationDeciderTests`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the filter. Expected: PASS.
- [ ] **Step 5: Commit** `feat(kit): notification decision rule`

### Task 11: App project, places, location and forecast view model

**Files:**
- Create: `project.yml`, `AstroForecast/App/{AstroForecastApp,AppModel}.swift`, `AstroForecast/Places/{PlaceStore,LocationProvider}.swift`, `AstroForecast/Forecast/ForecastViewModel.swift`, `AstroForecast/Localizable.xcstrings`, `AstroForecast/Assets.xcassets`
- Test: `AstroForecastTests/{PlaceStoreTests,ForecastViewModelTests}.swift`

**Interfaces:**
- Consumes: `Place`, `Coordinate`, `OpenMeteoClient`, `ForecastBuilder`, `NightForecast`
- Produces:
  - `@MainActor @Observable final class PlaceStore { init(fileURL: URL); private(set) var saved: [Place]; private(set) var current: Place?; func add(_: Place); func rename(id: UUID, to: String); func move(from: IndexSet, to: Int); func delete(id: UUID); func updateCurrentLocation(_ c: Coordinate, name: String) }`: `current` stores `c.rounded(toPlaces: 2)`. Persists `{saved, current}` as JSON on every mutation.
  - `@MainActor @Observable final class LocationProvider { var authorization: CLAuthorizationStatus; func requestWhenInUse(); func currentCoordinate() async -> Coordinate? }`, with the name reverse-geocoded via `CLGeocoder` (falls back to the formatted coordinate).
  - `@MainActor @Observable final class ForecastViewModel { enum State: Equatable { case noPlace, loading, loaded(nights: [NightForecast], fetchedAt: Date, isStale: Bool), failed(OpenMeteoError) }; var selectedPlaceID: UUID?; private(set) var state: State; init(client: OpenMeteoClient, places: PlaceStore, now: @escaping () -> Date = Date.init); func load(forceRefresh: Bool = false) async }`: `isStale` = served from cache after an error. `noPlace` when no current location and no saved places.
  - `AppModel` builds and holds the store, client (cache in `Caches/forecasts`, places in `Application Support/places.json`), location provider and view model.

`project.yml`: app target `AstroForecast` (iOS 17, bundle id per constraints, local package dependency `AstroForecastKit`, `NSLocationWhenInUseUsageDescription` = "Used to forecast observing conditions where you are.", `UIBackgroundModes: [fetch]`, `BGTaskSchedulerPermittedIdentifiers` with the refresh id, `CFBundleLocalizations` for the 6 languages, `developmentRegion: en`). Unit test target `AstroForecastTests`. Scheme `AstroForecast` with tests.

- [ ] **Step 1: Write failing tests:** `PlaceStoreTests`: `persistsAcrossInstances`, `currentLocationRounded` (51.50735 → 51.51), `reorderAndDelete`. `ForecastViewModelTests` with a stub `HTTPFetching` from fixtures: `noPlacesGivesNoPlaceState`, `loadsNights` (7 nights), `offlineFirstLaunchFails` (`.failed(.offlineNoCache)`), `offlineWithCacheIsStale`.
- [ ] **Step 2: Run** `xcodegen generate && xcodebuild test -project AstroForecast.xcodeproj -scheme AstroForecast -destination 'platform=iOS Simulator,name=iPhone 17e' -quiet`. Expected: FAIL (types missing).
- [ ] **Step 3: Implement** the files above. The app's root view is a placeholder `Text` for now.
- [ ] **Step 4: Run** the same command. Expected: `** TEST SUCCEEDED **`.
- [ ] **Step 5: Commit** `feat(app): project, place store, location and forecast view model`

### Task 12: Main screen and night detail

**Files:** Create `Forecast/{ForecastView,NightRow,NightDetailView,LimitingFactorText}.swift`, `Settings/Formatters.swift`. Modify `AstroForecastApp.swift` (root = `ForecastView`). Test `AstroForecastTests/LimitingFactorTextTests.swift`, `FormattersTests.swift`.

**Interfaces:**
- Consumes: `ForecastViewModel`, `NightForecast`, `HourForecast`, `LimitingFactor`
- Produces:
  - `enum LimitingFactorText { static func text(_: LimitingFactor) -> LocalizedStringResource }`, e.g. "Moon \(p)%", "Jet stream \(v) m/s" (speed through `Formatters.speed`), "Cloud \(p)%", "Haze", "Twilight", "Turbulent air".
  - `enum Formatters { static func time(_: Date, in: TimeZone) -> String; static func nightTitle(_: NightWindow, isTonight: Bool) -> String; static func speed(_ ms: Double, unit: UnitSpeed) -> String; static func temperature(_ c: Double, unit: UnitTemperature) -> String; static func zoneLabelIfDifferent(_: TimeZone) -> String? }`

Layout per spec 10.1 and 10.2: a place menu at the top with a 📍 button. The "Tonight" card shows both scores as 5 dots plus a label, the reason line, the best window, and the dark interval ("No darkness tonight" when `darkness == .none`). Next comes a list of the remaining nights. Low-confidence nights are drawn at 0.5 opacity with a "Low confidence" caption, and planetary uses `seeingConfidence`. Pull to refresh calls `load(forceRefresh: true)`. A stale banner reads "Offline — showing forecast from \(relative time)". The `.failed` state shows a message and a Retry button. `.noPlace` shows "Add a place or allow location" with buttons for both. The night detail is a horizontal `ScrollView` grid with rows as in spec 10.2, columns per dark hour, best-window columns highlighted, and a ⚠ on dew-risk hours. Tapping a seeing cell shows its `arcseconds` band ("≈1.0–1.5″"). This is the only place arcseconds appear.

- [ ] **Step 1: Write failing tests:** `zoneLabelHiddenForDeviceZone` / `zoneLabelShownForOtherZone`; `timeUsesPlaceZone` (21:00 UTC in Asia/Tokyo → "06:00" under `en_GB` locale); `speedConversion` (10 m/s → "36 km/h" for `.kilometersPerHour`); `limitingFactorMoon` (resolved English string == "Moon 78%").
- [ ] **Step 2: Run** the Task 11 xcodebuild command. Expected: FAIL.
- [ ] **Step 3: Implement** the views and formatters. All literal strings go into `Localizable.xcstrings` (Xcode extracts them on build; check the catalog is updated).
- [ ] **Step 4: Run** tests. Expected: `** TEST SUCCEEDED **`. Then launch in the simulator (`xcrun simctl launch`, or use the `run` skill), take a screenshot, and check the tonight card and detail grid render with live data.
- [ ] **Step 5: Commit** `feat(app): forecast and night detail screens`

### Task 13: Places management

**Files:** Create `Places/{PlacesView,AddPlaceView}.swift`. Test `AstroForecastTests/AddPlaceViewModelTests.swift`.

**Interfaces:**
- Consumes: `PlaceStore`, `OpenMeteoClient.search`, `CoordinateParser`
- Produces: `@MainActor @Observable final class AddPlaceViewModel { var query: String; private(set) var results: [GeocodingResult]; private(set) var parsedCoordinate: Coordinate?; func update() async /* debounced 300 ms */; func place(from: GeocodingResult) -> Place; func place(from: Coordinate, name: String) -> Place }`

Behaviour: if `CoordinateParser.parse(query)` succeeds, show a "Use coordinates" row (name field prefilled with the formatted coordinate) and skip the search. Otherwise, when the query is ≥ 2 characters, search with `Locale.current.language.languageCode?.identifier ?? "en"`. PlacesView lists the saved places with rename (alert text field), swipe-to-delete and reorder.

- [ ] **Step 1: Write failing tests:** `coordinateQuerySkipsSearch` (`"48,8566; 2,3522"` → `parsedCoordinate` set, 0 fetches), `shortQueryNoSearch`, `nameQuerySearches` (stub returns the Paris fixture → results non-empty).
- [ ] **Step 2: Run** tests. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** tests. Expected: PASS. Manually add "Paris" and a coordinate place in the simulator.
- [ ] **Step 5: Commit** `feat(app): add, rename, reorder and delete places`

### Task 14: Settings, About and notifications

**Files:** Create `Settings/{Settings,SettingsView,AboutView}.swift`, `Notifications/NotificationScheduler.swift`, `App/BackgroundRefresh.swift`. Test `AstroForecastTests/{SettingsTests,NotificationSchedulerTests}.swift`.

**Interfaces:**
- Consumes: `NotificationRule`, `NotificationDecider`, `OpenMeteoClient`, `ForecastBuilder`, `PlaceStore`
- Produces:
  - `@MainActor @Observable final class Settings { var temperatureUnit: UnitTemperature?; var speedUnit: UnitSpeed? /* nil = locale default */; var notificationRule: NotificationRule; var sentNightKeys: Set<String> }`, persisted in `UserDefaults` (rule as JSON, and keys pruned to the last 14).
  - `protocol NotificationCenterProtocol { func add(_: UNNotificationRequest) async throws; func requestAuthorization() async throws -> Bool }` (UNUserNotificationCenter conforms).
  - `struct NotificationScheduler { func scheduleIfNeeded(decision: NotificationDecision, placeName: String, rule: NotificationRule, now: Date, center: NotificationCenterProtocol) async throws }`: delivers at today's `hour:minute` (device zone) with `UNCalendarNotificationTrigger` if that's still ahead, else immediately (`trigger: nil`). The body is localized "\(kind): \(rating) \(start)–\(end) · \(placeName)", with times in the place's zone.
  - `enum BackgroundRefresh { static func register(appModel:); static func scheduleNext(rule:, now:) }`: `BGAppRefreshTaskRequest` with `earliestBeginDate` = 60 min before the next target time. The handler loads the rule's place (or `PlaceStore.current`), fetches, builds, decides, schedules, records `nightKey`, and reschedules.

SettingsView: unit pickers, and a Notifications section with a toggle (turning it on requests authorization; if denied, the toggle turns off and the app explains how to allow it in Settings), place picker, score picker, threshold picker, time picker, and a footnote: "iOS decides exactly when background checks run, so this alert may arrive earlier or later than the time you choose." AboutView carries the content from Global Constraints, plus a plain-language "How scores work" paragraph with the heuristic caveat.

- [ ] **Step 1: Write failing tests:** `ruleDefaultsOff` (fresh `Settings` → `enabled == false`), `rulePersists`, `schedulesAtTargetTimeWhenAhead` (now 10:00, rule 16:00 → calendar trigger hour 16), `deliversImmediatelyWhenPast` (now 17:00 → trigger nil), `bodyUsesPlaceZone`.
- [ ] **Step 2: Run** tests. Expected: FAIL.
- [ ] **Step 3: Implement.** Register the background task in `AstroForecastApp.init`, and schedule on `scenePhase == .background` when the rule is enabled.
- [ ] **Step 4: Run** tests. Expected: PASS. Manually trigger the task in the simulator with the debugger command `e -l objc -- (void)[[BGTaskScheduler sharedScheduler] _simulateLaunchForTaskWithIdentifier:@"io.github.dewmercer.AstroForecast.refresh"]` and confirm a notification appears when the threshold is set to Bad.
- [ ] **Step 5: Commit** `feat(app): settings, about and evening notifications`

### Task 15: Translations, seeing spot-check and docs

**Files:** Modify `AstroForecast/Localizable.xcstrings`, `docs/seeing-algorithm.md`, `CLAUDE.md`. Create `scripts/check-localizations.py`.

- [ ] **Step 1: Write the check script** `scripts/check-localizations.py <xcstrings>`. It exits non-zero and lists the keys lacking any of `fr, de, nl, pt-BR, es` (keys with `"shouldTranslate": false` are skipped). Run it. Expected: FAIL, listing the missing keys.
- [ ] **Step 2: Translate** every key into the 5 languages with `"state": "needs_review"`. Use astronomy terms as amateurs use them: seeing = "seeing" in all 5; transparency = transparence / Transparenz / transparantie / transparência / transparencia; deep sky = ciel profond / Deep-Sky / deep-sky / céu profundo / cielo profundo.
- [ ] **Step 3: Run** `python3 scripts/check-localizations.py AstroForecast/Localizable.xcstrings`. Expected: exit 0. Launch in the simulator with `-AppleLanguages "(de)"` and `"(pt-BR)"` and screenshot to confirm nothing is truncated.
- [ ] **Step 4: Spot-check seeing.** For 3 locations (London, Denver 39.74/−104.99, Sydney −33.87/151.21), compare our hourly seeing for tonight with 7Timer! (`https://www.7timer.info/bin/astro.php?lon=…&lat=…&output=json`, seeing 1–8, where lower is better) and Meteoblue's astronomy seeing page. Record a table in `docs/seeing-algorithm.md` → "Spot checks (v1)", with date, location, ours, 7Timer! and Meteoblue, plus one line on agreement. Change coefficients only if ours is clearly inverted relative to both. If you do, bump `SeeingModel.version` and re-run `swift test`.
- [ ] **Step 5: Update CLAUDE.md:** commands (`cd AstroForecastKit && swift test`, `swift test --filter <Suite>`, `xcodegen generate`, the xcodebuild test command, the localization check) and a short architecture note (Kit is Foundation-only, the app owns platform concerns, the spec and plan paths).
- [ ] **Step 6: Commit** `chore: translations, seeing spot-check and developer docs`
