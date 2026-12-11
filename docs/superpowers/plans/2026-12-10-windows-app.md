# AstroForecast for Windows Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a polished, unsigned, per-user Windows 11 app for friends without Apple devices. It shows the same scores as the Apple apps.

**Architecture:**
- **Engine:** a C# port of AstroForecastKit (`AstroForecast.Core`, .NET LTS, NodaTime). It is held to the Swift engine by golden-file parity tests that a Swift exporter generates.
- **App:** a WinUI 3 app (Windows App SDK, unpackaged, self-contained) with thin XAML over tested view models.
- **Build:** GitHub Actions on `windows-latest` builds, tests and packages a per-user installer.

**Tech Stack:**
- C#, .NET (current LTS supported by the Windows App SDK).
- WinUI 3 / Windows App SDK, CommunityToolkit.Mvvm.
- NodaTime, xUnit.
- Swift (the parity exporter).
- GitHub Actions; an installer tool from Inno Setup, Velopack or WiX.

**Spec:** `docs/superpowers/specs/2026-12-10-windows-app-design.md`. Its "Decisions from the builder check" section is binding and overrides earlier text.

## Global Constraints

- **The Swift code is authoritative:**
  - for the engine, the Kit;
  - for features and layout, the Mac paths in `AstroForecast/`;
  - for the alert flow, the iOS `BackgroundRefresh` and `NotificationScheduler`.
  - Never change Swift scoring for parity. When a parity fixture hour flips a rating because of last-bit trig differences, replace it with an hour clear of the threshold and note the case in the test.
- **Parity:** ratings, windows, limiting factors and notification decisions must match exactly. Intermediate values must agree within 1e-6.
- **Core:**
  - Builds and tests on macOS with `dotnet test`, with no Windows APIs.
  - Uses NodaTime's bundled tzdb for every IANA zone.
- **Privacy:**
  - Coordinates are rounded to 2 decimals before any request or storage.
  - The only destinations are the existing Open-Meteo hosts.
  - No telemetry, no update check, no crash reporting.
- **Storage:** `%LOCALAPPDATA%\AstroForecast\`, with places, settings and a forecast cache (1 h).
- **Languages:** en, fr, de, nl, pt-BR, es.
  - Apple strings come from `AstroForecast/Localizable.xcstrings`.
  - Windows-only strings go in `windows/Strings/Windows.xcstrings`, machine-drafted and marked `needs_review`.
  - `scripts/check-localizations.py` must pass on both catalogs.
- **Packaging:**
  - unsigned;
  - per-user, with no admin rights;
  - self-contained (it bundles .NET and the Windows App SDK);
  - x64;
  - a Start menu entry;
  - uninstallable from Settings › Apps.
- **Design:**
  - Windows 11 look: Mica, system light and dark themes, Fluent controls.
  - Minimum window size about 900×600 effective pixels.
  - Shortcuts: F5/Ctrl+R to refresh, Ctrl+N to add a place, Ctrl+, for Settings.
- **Commits:** every commit ends with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. The Apple targets' tests must stay green in every task that touches Swift.

## Review Focus

1. **Time zone and night boundary.** A place whose zone differs from the PC's zone, including the date-line fixture, must show the same nights and hours as the Mac. Test in Task 2, `NightCalendar_MatchesSwift_ForAucklandFromLondonPc`.
2. **Offline or failed fetch.** With a cache, the app shows the cached scores marked stale after 6 h. Without one, it shows a clear message, never a blank or a crash. Test in Task 3, `Client_ReturnsCacheWhenOffline`, and in Task 5, `NightsViewModel_ShowsUnavailableWithoutCache`.
3. **Location denied, or the location service off.** The app works with saved places only and offers the settings link. Test in Task 6, `PlacesViewModel_WithoutLocation_UsesSavedPlaces`.
4. **Comma decimal separators.** fr, de, nl, es and pt-BR locales must parse, display and store coordinates and numbers correctly. All JSON and requests use the invariant culture. Test in Task 3, `Requests_UseInvariantCulture_UnderFrFR`, and in Task 6, `CoordinateEntry_AcceptsLocaleDecimal`.
5. **The PC is off at alert time.** The task runs late and still notifies only while tonight's window hasn't ended, once per night. Test in Task 7, `EveningCheck_LateRun_NotifiesOnlyBeforeWindowEnds`.

---

### Task 1: Swift parity exporter and fixtures

**Files:**
- Create the Kit executable target `AstroForecastKit/Sources/ParityExport/main.swift`, and add it to `Package.swift` as an `executableTarget` depending on AstroForecastKit. The library stays Foundation-only.
- Create `windows/Parity/inputs/*.json`, recorded Open-Meteo forecast and air-quality responses, one pair per case.
- Create `windows/Parity/cases.json`, listing each case: id, lat, lon, name, `now` (ISO-8601), and options (ignoreMoon).
- Create `windows/Parity/expected/*.json`, the exporter's output.
- Create `scripts/record-parity-inputs.sh`, which fetches inputs for the cases with the Kit's exact request URLs. It is dev-only and never run by CI.

**Cases (at least 8):**
- London (existing fixture);
- forecast-nulls;
- Tromsø in June (no dark hours);
- Auckland (date line, southern hemisphere);
- Sydney;
- a high-AOD wildfire case;
- one full Moon night and one new Moon night;
- strong jet-stream seeing.

**Exporter output for each case:**
- every `NightForecast`: window, darkness, planetary and deep-sky `NightScore` (rating, limiting factor, window), and confidence;
- every `HourForecast`, with these intermediates:
  - seeing estimate and terms;
  - transparency;
  - Sun and Moon altitude;
  - Moon illumination;
  - dew flag;
  - cloud values;
- the `TonightSummary`;
- `NotificationDecider.decide` for rules covering each `ScoreKind` × the thresholds Poor, Good and Excellent.

Dates are written as ISO-8601 UTC, and doubles in round-trip format.

- [ ] Write the exporter so that it decodes inputs through `OpenMeteoDecoder` and `AirQualityDecoder`, builds with `ForecastBuilder.build` and the fixed `now`, and writes the expected files deterministically, with sorted keys.
- [ ] Record the inputs: run `scripts/record-parity-inputs.sh`.
- [ ] Run `swift run ParityExport windows/Parity` twice. Expected: identical output, which `git diff --exit-code` confirms on the second run.
- [ ] Kit `swift test` and the iOS, Mac and watch tests stay green.
- [ ] Add to CLAUDE.md: "Scoring changes in the Kit must be ported to `windows/AstroForecast.Core` in the same commit; regenerate parity fixtures with `swift run --package-path AstroForecastKit ParityExport windows/Parity`."
- [ ] Commit `feat(parity): Swift exporter and recorded parity fixtures`.

### Task 2: Core scaffold, models and astronomy

**Files:**
- Create `windows/AstroForecast.sln`, `windows/AstroForecast.Core/AstroForecast.Core.csproj` (class library, nullable enabled, NodaTime), and `windows/AstroForecast.Core.Tests/` (xUnit).
- Create in Core:
  - `Models/{Coordinate,Place,Rating}.cs`
  - `Astronomy/{AstroMath,Solar,Lunar,MoonRiseSet,NightCalendar}.cs`
  - `Input/CoordinateParser.cs`
- Create `windows/Directory.Build.props`, with shared settings: LangVersion, TreatWarningsAsErrors and the invariant globalization off.

**Interfaces:**
- Produces C# equivalents named after the Swift types: `Coordinate`, `Place`, `Rating`, `Solar`, `Lunar`, `NightCalendar`, `NightWindow`, `Darkness`, `MoonNight`, `CoordinateParser`.
  - Records or structs, with PascalCase members.
  - Swift `Date` becomes `Instant`, and the zone becomes `DateTimeZone` (NodaTime).
- `Coordinate.Rounded()` rounds to 2 decimals, the same as Swift.

- [ ] Port the Swift unit tests: `SolarTests`, `LunarTests`, `NightCalendarTests`, `CoordinateParserTests` and `ModelsTests`, with the same cases and values.
- [ ] Add a parity test that checks the night windows and the Sun and Moon values against `windows/Parity/expected`, including `NightCalendar_MatchesSwift_ForAucklandFromLondonPc`, which sets `TZ=Europe/London` for the process.
- [ ] RED, implement, GREEN: `dotnet test windows/AstroForecast.sln` on the Mac.
- [ ] Commit `feat(windows): core models and astronomy`.

### Task 3: Core Open-Meteo client, decoding, cache and geocoding

**Files:** create in Core:
- `OpenMeteo/{ForecastRequest,AirQuality,Geocoding,OpenMeteoDecoder,WeatherForecast,ForecastCache,OpenMeteoClient}.cs`;
- `IHttpFetcher` (an HttpClient implementation, with a fake in the tests).

**Interfaces:**
- `OpenMeteoClient.LoadAsync(Coordinate, CancellationToken)` returns `ForecastResult`, which holds the bundle, `FetchedAt` and `IsStale`. It has the same semantics as Swift:
  - a 1 h cache;
  - stale-on-failure;
  - a 6 h stale threshold for display.
- The `ForecastCache` directory is injected.
- `GeocodingRequest` and `GeocodingDecoder` take the language parameter, as in Swift.

**Requests:** the request URLs must be byte-identical to Swift's for the same coordinate and options: the same parameters and order, with rounded coordinates. Test this by comparing against the URL strings the Swift tests assert.

- [ ] Port `ForecastDecodingTests`, `OpenMeteoClientTests`, `GeocodingTests` and `AirQualityTests`.
- [ ] Add `Requests_UseInvariantCulture_UnderFrFR`: with CurrentCulture set to fr-FR, the URLs and the cache JSON use "." decimals.
- [ ] Add `Client_ReturnsCacheWhenOffline`.
- [ ] RED, implement, GREEN on the Mac.
- [ ] Commit `feat(windows): core Open-Meteo client`.

### Task 4: Core scoring, night assembly and parity

**Files:** create in Core:
- `Seeing/{SeeingModel,TransparencyModel,DewModel,Scoring}.cs`
- `Forecast/{BestWindow,ForecastBuilder,ForecastModels,TonightSummary}.cs`
- `Notifications/NotificationDecider.cs`
- `Widget/WidgetPlace.cs`, for the "same as app" place resolution the app reuses

Test in `windows/AstroForecast.Core.Tests/ParityTests.cs`.

**Interfaces:**
- `ForecastBuilder.Build(WeatherForecast, AirQuality?, Place, Instant now, ScoringOptions)` returns `IReadOnlyList<NightForecast>`.
- `TonightSummary.Make(...)` and `NotificationDecider.Decide(...)` have the same parameters as Swift.

- [ ] Port `SeeingModelTests`, `TransparencyTests`, `DewTests`, `ScoringTests`, `BestWindowTests`, `ForecastBuilderTests`, `TonightSummaryTests` and `NotificationDeciderTests`.
- [ ] Write `ParityTests`. For every case in `cases.json`, build from the recorded inputs and compare against `expected/`:
  - ratings, windows, limiting factors and decisions exactly;
  - intermediate values within 1e-6.
  - On a mismatch, report the case, the night and hour, the field, and both values.
- [ ] RED, implement, GREEN. Every parity case passes on the Mac.
- [ ] Commit `feat(windows): core scoring with Swift parity`.

### Task 5: WinUI app shell, CI, nights and detail (Checkpoint 1)

**Files:**
- Create `windows/AstroForecast.App/`, a WinUI 3 app: unpackaged (`WindowsPackageType=None`), self-contained, x64, using CommunityToolkit.Mvvm.
- Create `windows/AstroForecast.ViewModels/`, a class library with no Windows APIs, so it builds and tests on the Mac, and `windows/AstroForecast.ViewModels.Tests/` (xUnit).
- Create `.github/workflows/windows.yml`. It runs on `windows-latest` on pushes that touch `windows/**`, on `main`, and on `workflow_dispatch`. It restores, runs `dotnet test` on Core and ViewModels, and builds the App in Release.
- ViewModels:
  - `NightsViewModel`, holding nights, the selection, a stale flag and states;
  - `NightDetailViewModel`, with the hourly rows and the same rows as the Mac grid;
  - `AppStore`, holding places, settings and the selected place as JSON in an injected directory.
- App views: `MainWindow` (Mica, a custom title bar with the place picker, Refresh and Settings), `NightsList`, `NightDetail` (with the horizontally scrolling hourly grid).

**States:**
- loading;
- forecast;
- stale (dimmed, with "Can't update" after 6 h);
- unavailable with no cache;
- no places, which shows "Add a place";
- no dark hours.

- [ ] Write the ViewModel tests:
  - `NightsViewModel_ShowsUnavailableWithoutCache`
  - `NightsViewModel_MarksStaleAfterSixHours`
  - `NightsViewModel_DefaultsToTonightFirstNightWithDarkHours`
  - `AppStore_RoundTripsPlacesAndSelection`
  - `NightDetail_RowsMatchMacGrid`, with the row list taken from the Mac `HourlyGrid`.
- [ ] RED, implement, GREEN on the Mac (ViewModels).
- [ ] Push the branch. The CI must be green, and the App must build. Read the CI with `gh run watch` and `gh run view --log-failed`.
- [ ] Have CI upload the unpackaged build as an artifact (`AstroForecast-win-x64.zip`).
- [ ] **Checkpoint 1:** write `windows/CHECKLIST-1.md`, covering:
  - downloading the artifact and running the app;
  - London shows real data;
  - light and dark themes;
  - resizing to the minimum size;
  - the hourly grid scrolling.
  - Report to the controller that the user's check is needed. Don't wait: carry on to Task 6.
- [ ] Commit `feat(windows): app shell, nights and detail`.

### Task 6: Places, location, settings, About and localization

**Files:**
- ViewModels: `PlacesViewModel` (add by search or coordinates, rename, reorder, delete), `SettingsViewModel` (units, UTC time, ignore the Moon), `LocationService` (an interface; the Windows implementation uses `Windows.Devices.Geolocation` and rounds to 2 decimals).
- Views: `PlacesDialog`, `AddPlaceDialog` (Ctrl+N), `SettingsPage` (Windows 11 setting cards), `AboutPage` (credits text copied from the README Credits section).
- Localization:
  - `scripts/xcstrings-to-resw.py` generates `windows/AstroForecast.App/Strings/<lang>/Resources.resw` from `AstroForecast/Localizable.xcstrings` and `windows/Strings/Windows.xcstrings`.
  - It converts `%@`/`%d`/`%1$@` to `{0}`/`{1}`.
  - It fails on a missing language or a specifier mismatch.
  - It runs in CI before the build; the outputs are git-ignored.
- `windows/Strings/Windows.xcstrings`, holding the Windows-only strings in 5 languages, marked `needs_review`.

**Units:** automatic from `RegionInfo.CurrentRegion.IsMetric` (with the US → °F and mph, matching `UnitKeys` in `AstroForecast/Shared/DisplaySettings.swift`), and overridable with the same keys.

- [ ] Write the tests:
  - `PlacesViewModel_WithoutLocation_UsesSavedPlaces`
  - `PlacesViewModel_DeleteSelected_FallsBack` (same as Swift `WidgetPlace.resolve`)
  - `CoordinateEntry_AcceptsLocaleDecimal` (fr-FR "48,85")
  - `Settings_AutomaticUnitsFollowRegion`
  - `XcstringsToResw_ConvertsSpecifiers` (Python unittest, run in CI and on the Mac)
  - `LocationIsRoundedBeforeUse`
- [ ] RED, implement, GREEN. Run `python3 scripts/check-localizations.py AstroForecast/Localizable.xcstrings AstroForecast/InfoPlist.xcstrings windows/Strings/Windows.xcstrings`; it must pass.
- [ ] The CI is green.
- [ ] Commit `feat(windows): places, settings, about, six languages`.

### Task 7: Evening alert (Checkpoint 2)

**Files:**
- ViewModels: `AlertSettingsViewModel` (on/off, place, score kind, threshold, time); `EveningCheck` (a pure decision function plus a sent-keys store).
- App:
  - `Program`/`App` handles `--evening-check`: headless, no window, then exits.
  - `ScheduledTaskService` registers or deletes a per-user task, `AstroForecast Evening Check`, through the Task Scheduler COM API or `schtasks`. It is a daily trigger at the set time, with `StartWhenAvailable=true`.
  - `NotificationService` uses `AppNotificationManager`; it is unpackaged, so it registers at startup. Clicking a notification activates the app with `place` and `date` arguments and opens that night.

**Behaviour (iOS reference):**
- **What it checks:** the chosen place (nil = current location), tonight from `NightForecast.defaultNight`, and `NotificationDecider.Decide` with the sent keys.
- **When it notifies:** right away when run. On a late run, it skips if the decision's window has ended.
- **Once per night:** it records the night key after showing the notification.

The settings page says the alert only fires while the PC is on and you're signed in.

- [ ] Write the tests:
  - `EveningCheck_LateRun_NotifiesOnlyBeforeWindowEnds`
  - `EveningCheck_OncePerNight`
  - `EveningCheck_BelowThreshold_NoNotification`
  - `AlertSettings_TogglesScheduledTask` (with a fake task service)
  - `NotificationActivation_OpensPlaceAndNight` (argument parsing)
- [ ] RED, implement, GREEN. The CI is green.
- [ ] **Checkpoint 2:** write `windows/CHECKLIST-2.md`, covering:
  - every feature;
  - all six languages, switched through the Windows display language or `--lang` (DEBUG only);
  - the alert: set it two minutes ahead with a low threshold, then click the notification;
  - location allowed and denied.
- [ ] Commit `feat(windows): evening alert`.

### Task 8: Installer, delivery and docs (Checkpoint 3)

**Files:**
- The installer project in `windows/installer/`, using the chosen tool.
  - It installs to `%LOCALAPPDATA%\Programs\AstroForecast`, with a Start menu shortcut and an entry in Settings › Apps.
  - On uninstall, it deletes the scheduled task and asks whether to keep `%LOCALAPPDATA%\AstroForecast` data (the default is keep).
- `.github/workflows/windows.yml` builds the installer on `main` and on `workflow_dispatch`, and uploads `AstroForecast-Setup-<version>-x64.exe`. The version is the Apple marketing version, plus the run number as the build number.
- README: a "Windows" section with what it is, how to get it (from the person who shared it), the SmartScreen steps (More info → Run anyway), and a screenshot placeholder `docs/images/windows-window.png`. The user supplies the screenshot from their PC: London, en-GB, dark.
- PRIVACY.md: a Windows section covering the same destinations and rounding, storage in `%LOCALAPPDATA%\AstroForecast`, the scheduled task, and that nothing else is contacted.
- CLAUDE.md:
  - the Windows commands (`dotnet test windows/AstroForecast.sln`, the generator, the parity regeneration);
  - the CI workflow;
  - the parity rule.

Steps:
- [ ] Write `Installer_ManifestIsPerUser`. It is a CI step that asserts the installer script has no admin elevation (`PrivilegesRequired=lowest`, or the equivalent for the tool).
- [ ] The CI produces the installer artifact. Download it with `gh run download` and check its size and name.
- [ ] **Checkpoint 3:** write `windows/CHECKLIST-3.md`, covering:
  - installing on a clean user account;
  - SmartScreen;
  - the Start menu;
  - the first-run location prompt;
  - uninstalling, both keeping and removing data;
  - confirming the scheduled task is removed.
- [ ] Commit `feat(windows): installer and docs`.
