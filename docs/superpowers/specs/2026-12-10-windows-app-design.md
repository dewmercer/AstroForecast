# AstroForecast for Windows: design

Date: 2026-12-10. Status: draft, for the user's approval.

## Intent

The user wants AstroForecast for friends who have no Apple device and use Windows PCs. It should be a **polished** Windows app, not a bare utility. It answers the same question as the Apple apps, "is it worth setting up tonight?", with the same scores. When the user and a friend talk about a night, their apps must agree.

The user has a Windows PC and will test builds on it. Development happens on a Mac.

## Goals

- **A native Windows 11 app**:
  - WinUI 3 / Windows App SDK, C#, .NET.
  - It looks like it belongs on Windows 11: Mica backdrop, light and dark themes that follow the system, Fluent controls, keyboard shortcuts, and a sensible window minimum size.
- **Feature parity with the Mac app**, minus what is listed under Non-goals:
  - The nights list beside the night detail, with the full hourly grid. Each night has planetary and deep-sky scores, limiting factors, best windows (with "1 h only"), dew, and the Moon.
  - Places:
    - current location, through Windows location, rounded to 2 decimals (about 1 km);
    - saved places, through search (Open-Meteo geocoding) or coordinates in decimal or DMS;
    - rename, reorder and delete;
    - the last viewed place is remembered.
  - Settings: temperature and speed units (automatic from the region, or chosen), local or UTC time, and ignore the Moon for deep sky.
  - The evening alert: an optional Windows notification, using the iPhone's rule (the same threshold, score choice, 2-hour minimum window, once per night, and the set time).
  - An About page with credits: Open-Meteo CC BY 4.0, CAMS, GeoNames, and Meeus.
- **The same scores as the Apple apps**, enforced by tests (see Score parity).
- **Six languages:** en, fr, de, nl, pt-BR and es, reusing the existing translations.
- **Easy to try:** a friend downloads one installer, runs it, and the app works.

## Non-goals (this version)

- Windows 11 widgets (the widget board).
- Syncing places or settings with Apple devices or between PCs.
- The Microsoft Store, code signing, and automatic updates. The user chose an unsigned download.
- Windows 10 polish. Windows 10 22H2 should run the app, but only Windows 11 is designed for and tested.
- ARM64 Windows builds, unless they are free to add (left to the builder).

## Anti-goals

- **Scores that differ from the Apple apps** for the same forecast data.
- **New data leaving the PC.** The Windows app makes the same Open-Meteo requests with the same rounded coordinates and contacts nothing else: no telemetry, no update check, no crash reporting.
- **An app that feels like a port.** That means iOS-style controls, Mac-style menus, or touch-sized everything.
- **An installer that needs admin rights** or leaves things behind on uninstall, apart from the user's own data, which uninstall should offer to keep.

## Approaches considered

| | Approach | Trade-off | Decision |
|---|---|---|---|
| A | Swift everywhere: the Swift engine with WinUI through community Swift/WinRT bindings | Identical engine, but immature tooling. Gaps are likely to block polish, and nothing builds on a Mac. | Rejected |
| B | C# WinUI 3 app calling the Swift engine as a native DLL | Native UI and a shared engine, but two toolchains, a hand-made C bridge, and the Swift runtime shipped inside | Rejected |
| C | C# WinUI 3 app with a C# port of the engine, kept in step by golden-file tests generated from the Swift engine | Mainstream Windows tooling, the most polish for the effort, and the engine is testable on the Mac. The cost is two engines to keep in step. | **Chosen by the user** |

## Design

### Repository layout

`windows/` in this repo:
- `windows/AstroForecast.Core/`: the engine port, a .NET class library.
  - It covers the OpenMeteo client and models, astronomy (Meeus), seeing, transparency, dew, scoring, night assembly, best windows, the coordinate parser, geocoding, and the notification decider.
  - It has no Windows dependencies, so it builds and tests on macOS with `dotnet test`.
- `windows/AstroForecast.Core.Tests/`: unit tests and the parity tests.
- `windows/AstroForecast.App/`: the WinUI 3 app (Windows App SDK).
- A solution file in `windows/`.

The Swift Kit stays the reference implementation. **When the scoring changes in Swift, the C# port changes in the same commit, and the parity fixtures are regenerated.** CLAUDE.md gains this rule.

### Score parity

- **Golden files:** a Swift test-support tool (a Kit test, or a small executable target) runs the Kit over a set of recorded inputs and writes the outputs as JSON. The C# tests load the same inputs and must reproduce the outputs.
- **Inputs:**
  - the existing fixtures (`forecast-london.json`, `forecast-nulls.json`, air quality);
  - more recorded forecasts that cover:
    - a high latitude in summer (no dark hours);
    - a southern hemisphere place;
    - a place across the date line;
    - a smoky or high-AOD case;
    - a full Moon and a new Moon;
    - strong jet-stream seeing.
- **Outputs compared:** for every night and hour:
  - the ratings (exact);
  - the intermediate values, which must match within 1e-6: seeing index, transparency, Sun and Moon altitudes, Moon illumination, and dew flags;
  - the night windows, best windows and limiting factors (exact);
  - the notification decisions (exact).
- **When fixtures change:** generating them is one command, documented in CLAUDE.md. The fixtures are committed.

### The app

- **Window:**
  - A `NavigationView`/split layout: the nights list on the left, and the night detail on the right with the hourly grid. The grid is a horizontally scrolling table with the same rows as the Mac.
  - The title bar carries the place picker, Refresh (F5 / Ctrl+R) and Settings.
  - Mica backdrop. The minimum size is the one at which the hourly grid stays usable, about 900×600 effective pixels.
- **Places:**
  - A dialog or page for managing places, with drag to reorder and inline rename.
  - Add a place by search or coordinates, with Ctrl+N.
- **Location:**
  - Uses `Windows.Devices.Geolocation`, rounded to 2 decimals before any use or storage.
  - If permission is denied or the location service is off, the app works with saved places only and shows a link to Windows location settings.
- **Settings:** a settings page in the Windows 11 style (setting cards).
- **Evening alert:**
  - The app is unpackaged, so it can't use packaged background tasks. Turning the alert on registers a per-user **Windows Task Scheduler** task. Turning it off removes the task.
  - The task runs the app's executable headless (`--evening-check`) daily, starting an hour before the set time, with "run as soon as possible after a missed start".
  - The headless run:
    1. fetches through the cache;
    2. applies the rule;
    3. shows an App SDK app notification at the set time, or immediately if that time has passed and the window hasn't ended;
    4. records the night key so it alerts once per night.
  - It only fires while the PC is on and the user is signed in. The settings page says so.
- **Storage:** places, settings and the forecast cache go in `%LOCALAPPDATA%\AstroForecast\`, as JSON in the same shapes as the Apple apps where practical. There is a 1-hour forecast cache, as on Apple.
- **Localization:** `.resw` resources for the 6 languages, generated from `AstroForecast/Localizable.xcstrings` by a script, so the translations have one source. Format specifiers are converted to .NET's style. The localization check covers the generated output, or the generator fails on mismatches.
- **Units:** automatic from the Windows region (metric or US), as on Apple, with the same choices to override.

### Packaging and delivery

- **Build:**
  - A GitHub Actions workflow on `windows-latest` builds, tests and packages on every push to main, and on manual dispatch.
  - The repo is private, so friends can't download from it. The user downloads the artifact and shares the installer however they like.
  - Windows runner minutes count double on the private plan, so builds should be lean.
- **Installer:**
  - A per-user installer (no admin), unsigned, self-contained (it bundles the .NET runtime and the Windows App SDK), for x64.
  - The tool is left to the builder, among Inno Setup, Velopack and the WiX v5 bundle, but it must be per-user, uninstallable from Settings › Apps, and have a Start menu entry.
- **SmartScreen:** friends will see "Windows protected your PC" and need to choose "More info → Run anyway". The README gives these steps with a screenshot.
- **Versioning:** the same marketing version as the Apple apps. The build number comes from the CI run.

### Privacy

- PRIVACY.md gains a Windows section. It covers:
  - the same data and destinations as the Apple apps, through the rounded coordinates and Open-Meteo;
  - storage in `%LOCALAPPDATA%\AstroForecast`;
  - the scheduled task for the alert;
  - that nothing else is contacted.

### Testing

- **Engine:**
  - The C# unit tests are ported from the Swift tests where they make sense.
  - The parity tests (above).
  - All of these run on the Mac and in CI.
- **App:**
  - Unit tests for the view models: place resolution, settings, alert scheduling logic and the unit choice. These run in CI on Windows.
- **Manual,** by the user on their PC, with a checklist:
  - the installer;
  - the first-run location prompt;
  - light and dark themes;
  - resizing;
  - each language;
  - the alert firing;
  - uninstalling.
- **Screenshots:** the user takes them on their PC, or the CI renders them if practical. They use London and en_GB, matching the existing rule.

## Left to the builder

- The installer tool.
- Whether ARM64 builds come for free.
- The exact grid control and layout details within the parity goal.
- How the Swift golden-file generator is packaged: as a test with an environment flag, or as a separate executable target.
- The .NET version: the current LTS supported by the Windows App SDK.

## Decisions from the builder check (my calls, reviewable)

1. **Strings that exist only on Windows**, such as the scheduled-task note, the location-settings link, shortcut labels and the uninstall prompt:
   - They go in a Windows-only catalog, `windows/Strings/Windows.xcstrings`, in the same format as the Apple catalog.
   - They are machine-drafted in all 5 languages and marked `needs_review`, as on Apple.
   - The `.resw` generator merges both catalogs. `scripts/check-localizations.py` runs on both. The generator fails on a missing language or a format-specifier mismatch.
2. **Parity acceptance:**
   - Ratings, windows, limiting factors and notification decisions must match exactly. Intermediate values must agree within 1e-6.
   - Last-bit differences in trig functions can flip a rating that sits right on a threshold. If a fixture hour does that, it is replaced with one clear of the threshold, and the case is noted in the test.
   - The Swift engine is **not** changed for parity.
3. **Alert timing:** the iPhone schedules its notification for the set time. On Windows:
   - The scheduled task fires **at the set time**, with "run as soon as possible after a missed start". The headless run notifies straight away. No process waits in the background.
   - If the PC was off and the task runs late, it still notifies, as long as tonight's good window hasn't ended. That matches the iPhone's "deliver now once the time has passed".
   - Clicking the notification opens the app on that place and night, using the Windows App SDK's unpackaged notification activation (`AppNotificationManager.Register`).
4. **How the app is verified:**
   - The builder has `gh` access: it can push branches, run the Windows CI and read the results.
   - The bar for each task is: Core tests on the Mac, plus App compile and view-model tests in CI.
   - The user runs a manual pass on their PC at three checkpoints:
     1. the first window showing real data;
     2. feature complete;
     3. the installer.
   - The builder supplies a checklist for each pass. The user takes the screenshots on their PC.
   - Keep the logic in view models, so the XAML stays thin and the CI tests cover the behaviour.
5. **Source of truth:**
   - The Swift code is authoritative wherever it differs from this document.
   - The Kit is authoritative for the engine. The Mac app (`AstroForecast/`, macOS paths) is the reference for features and layout.
   - The iOS app's alert flow (`BackgroundRefresh`, `NotificationScheduler`) is the reference for the alert: which place, which night, once per night.
6. **Time zones:**
   - The Core uses **NodaTime** with its bundled tzdb, so the Mac and Windows evaluate Open-Meteo's IANA zones identically, independent of the Windows ICU version.
   - It is a new dependency, which is acceptable because the C# Core has no Foundation-only constraint.
