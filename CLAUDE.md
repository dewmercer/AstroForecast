# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project status

Astro Forecast is an iPhone, iPad and Mac app (plus a Windows app in `windows/` and an Android app in `android/`) (iOS 17+ and macOS 14+, SwiftUI; a split view on iPad at regular width; the Mac build is native Apple silicon only, arm64) with Home Screen, Lock Screen and Mac desktop widgets, plus a companion Apple Watch app (watchOS 10+) with complications. It forecasts astronomy observing conditions from Open-Meteo data: a planetary score (seeing) and a deep-sky score (cloud, transparency, darkness) per night, with an optional evening notification. v1 is feature complete. Version 1.2.0 (`MARKETING_VERSION` in `project.yml`; Android's `versionName` follows it). Bundle ids: the iPhone, iPad and Mac app is `org.davemercer.astroforecast` on both platforms (one App Store Connect record, universal purchase); widgets `org.davemercer.astroforecast.widgets`, watch `org.davemercer.astroforecast.watch`, complications `org.davemercer.astroforecast.watch.complications`. The iCloud key-value store (observing log) is pinned to `$(TeamIdentifierPrefix)org.davemercer.astroforecast` in both app entitlements so the iPhone, iPad and Mac share it; App Group ids are unchanged.

## Commands

```sh
# Kit (Foundation-only Swift package, runs on macOS)
cd AstroForecastKit && swift test
cd AstroForecastKit && swift test --filter SeeingModelTests   # one suite (Swift Testing)

# App: AstroForecast.xcodeproj is generated from project.yml and git-ignored, so generate it first
xcodegen generate
xcodebuild test -project AstroForecast.xcodeproj -scheme AstroForecast \
  -destination 'platform=iOS Simulator,name=iPhone 17e' -quiet
# One app suite (app and watch tests use Swift Testing too)
xcodebuild test -project AstroForecast.xcodeproj -scheme AstroForecast \
  -destination 'platform=iOS Simulator,name=iPhone 17e' -only-testing:AstroForecastTests/DeepLinkTests -quiet
# Mac (native Apple silicon)
xcodebuild test -project AstroForecast.xcodeproj -scheme AstroForecast \
  -destination 'platform=macOS,arch=arm64'
# The hand-kept Mac Info.plist must keep the shared keys of the generated iOS one (run xcodegen generate first)
python3 scripts/check-mac-infoplist.py
python3 scripts/check-mac-infoplist.py --self-test
# Mac release: archive, Developer ID export, DMG, notarize with the keychain profile "notary" (no prompt), staple DMG and app
scripts/make-dmg.sh --version 1.2.0          # --skip-notarize for a local test run; output build/dmg/AstroForecast-<version>.dmg
# TestFlight / App Store: archive, sign and upload the iOS (with watch) and Mac apps; see docs/app-store.md
scripts/app-store-upload.sh [--platform ios|mac|all] [--testflight-only] [--export-only]
scripts/testflight-ios.sh   # or scripts/testflight-mac.sh: one app; same options; refuses uncommitted changes
# iPad layout (split view at regular width): build or run on 'platform=iOS Simulator,name=iPad Pro 11-inch (M5)'

# Apple Watch (watchOS 10.5 simulator, the owner's Series 4); run xcodegen generate first
xcodebuild test -project AstroForecast.xcodeproj -scheme AstroForecastWatch \
  -destination 'platform=watchOS Simulator,name=Apple Watch Series 4 (44mm)'

# Localization: every key must have fr, de, nl, pt-BR and es with matching format specifiers
python3 scripts/check-localizations.py AstroForecast/Localizable.xcstrings AstroForecast/InfoPlist.xcstrings
python3 scripts/check-localizations.py --self-test
```

```sh
# Windows (engine and view models build and test on the Mac with the .NET 8 SDK; the WinUI app builds only in CI)
dotnet test windows/AstroForecast.sln
dotnet test windows/AstroForecast.sln --filter FullyQualifiedName~ParityTests   # filter by name (xUnit; also matches AstronomyParityTests)
python3 scripts/xcstrings-to-resw.py --out windows/AstroForecast.App/Strings --check-sources windows \
  AstroForecast/Localizable.xcstrings windows/Strings/Windows.xcstrings      # .resw (git-ignored); fails on gaps
python3 -m unittest discover -s scripts -p 'test_*.py'
scripts/install-git-hooks.sh                 # once per clone: pre-commit (headers, secrets, strings, Mac plist) and pre-push (quick tests)
python3 scripts/check-repo.py --all          # license headers and secrets on every tracked file (also CI: .github/workflows/checks.yml)
swift run --package-path AstroForecastKit ParityExport export windows/Parity   # regenerate parity fixtures
scripts/record-parity-inputs.sh   # dev only, hits the network: re-record parity inputs, then re-export
```

```sh
# Android (Gradle; JDK 21 and the Android SDK; the build generates strings.xml from the catalogs with python3)
cd android && ./gradlew test lint
cd android && ./gradlew :core:test --tests '*ParityTest*'     # one test class (JUnit 5)
cd android && ./gradlew :app:assembleDebug
cd android && ./gradlew :app:releaseApk   # signed with android/keystore.properties (git-ignored, never commit or print it)
python3 scripts/check-localizations.py AstroForecast/Localizable.xcstrings android/Strings/Android.xcstrings
```

The lightpollutionmap.info API key (automatic Bortle classes) is never committed: it lives in the git-ignored `AstroForecast/Config/LightPollution.local.xcconfig` (`LIGHTPOLLUTION_API_KEY = ...`). The Apple builds read it through `Shared.xcconfig`, `scripts/make-dmg.sh` and `app-store-upload.sh` refuse to run without it, and the Android Gradle build reads the same file (or the `LIGHTPOLLUTION_API_KEY` environment variable) into `BuildConfig`, with `packageRelease` failing when it is missing. Windows CI compiles it in from the `LIGHTPOLLUTION_API_KEY` repository secret; without it the app silently skips lookups. Never print it.

Android CI is `.github/workflows/android.yml` (ubuntu-latest, the same plain-git checkout): string checks, then `./gradlew test lint assembleDebug`. Release APKs are built and signed only on the owner's Mac.

Windows CI is `.github/workflows/windows.yml` (windows-latest): it checks out with plain git because the repo uses SHA-256 object ids (actions/checkout can't), generates the strings, runs the tests, publishes the app and builds the Inno Setup installer. Read results with `gh run watch` and `gh run view --log-failed`; the artifacts are the zip and `AstroForecast-Setup-<version>-x64.exe`.

BGTaskScheduler does not run in the Simulator, so the background evening check can only be exercised on a device.

README screenshots live in `docs/images/`: iPhone and iPad screens, `mac-window.png`, `widgets.png` and `watch.png`. Retake them, in English (en_GB, 24-hour), iPhone 17 Pro Max and iPad Pro 11-inch (M5) simulators, dark mode, whenever a change alters what they show. The Mac window is a window-only capture (`screencapture -l`) of a Debug build, dark mode. The widgets image is rendered from the real widget views. `watch.png` is the Tonight screen on the watchOS 10.5 Series 4 simulator, captured with `xcrun simctl io <udid> screenshot` and the DEBUG `-AFWatchSample` London seed (add `-AppleLanguages "(en-GB)" -AppleLocale en_GB` for 24-hour times). The Android screenshots (`docs/images/android-{nights,night,settings}.png`) come from the phone emulator, en-GB, 24-hour, dark mode. Use London as the place in every shot (`xcrun simctl location <device> set 51.5072,-0.1276` in the simulators), never your real location. Never commit the temporary launch hooks used to take them.

Signing is automatic with team 439DFSB44F (`CODE_SIGN_STYLE` and `DEVELOPMENT_TEAM` in `project.yml`).

## Architecture

- `AstroForecastKit/`: local Swift package with Open-Meteo fetching and caching, astronomy (Meeus), the seeing, transparency and dew models, scoring, night assembly and the notification rule. It imports Foundation only (no UIKit, SwiftUI, CoreLocation, UserNotifications or BackgroundTasks) so watchOS, macOS and a later Windows port can reuse it.
- Kit data flow: `OpenMeteo/` (`OpenMeteoClient` fetches forecast and air quality, `ForecastCache` stores them) → `Forecast/ForecastBuilder.build` runs the `Seeing/` models (seeing, transparency, dew) and `Scoring` per hour, using `Astronomy/` for twilight and moon, then groups hours into nights (`TonightSummary`, `BestWindow`) → `Notifications/NotificationDecider` decides the evening alert. `Sky/` (planets, deep-sky catalogue, meteor showers, eclipses) feeds "What's up". `Watch/` and `Widget/` hold the types those targets share with the app.
- `AstroForecast/`: the app for iPhone, iPad and Mac. It owns platform concerns: SwiftUI screens, view models, location, notifications, background refresh, settings and String Catalogs (`Localizable.xcstrings`, `InfoPlist.xcstrings`).
- `AstroForecastWidgets/`: the WidgetKit extension. Home Screen (small, medium) and Lock Screen (rectangular, circular, inline) widgets on iOS; desktop and Notification Center (small, medium) on the Mac, where the Score option is hidden. It compiles `AstroForecast/Shared/` and a few display helpers, and reads places and settings from the App Group.
- `AstroForecastWatch/`: the Apple Watch app (watchOS 10.0, embedded in the iPhone app only). It receives places and settings from the iPhone (`WatchSnapshot`), then fetches, scores and caches the forecast itself with the Kit. Its deployment target is watchOS 10.0 and it must keep the arm64_32 slice, because the owner's watch is a Series 4: never raise the target or drop that slice.
- `AstroForecastWatchComplications/`: the watch-face complications (circular, corner, rectangular, inline), embedded in the watch app. They read the snapshot and forecast cache from the watch App Group.
- `AstroForecast/Shared/`: code compiled into both the app and the widgets: App Group access, the places snapshot, shared settings, the one-time copy-only migration into the group, and widget reloading.
- App Group ids: iOS `group.org.davemercer.astroforecast`; macOS `439DFSB44F.org.davemercer.astroforecast` (team-prefixed). The watch app and its complications share their own watch App Group `group.org.davemercer.astroforecast.watch`.
- Deep links: `astroforecast://night?place=…&date=…`, used by the widgets.
- Mac: the Mac build uses the hand-kept `AstroForecast/Info-macOS.plist` (the iOS one is generated from `project.yml`); `scripts/check-mac-infoplist.py` catches drift. It has no evening alert. The app icon sources are in `design/icon/`.
- `windows/`: the Windows app (WinUI 3, .NET 8, unpackaged, per-user Inno Setup installer). `AstroForecast.Core` (Kit port), `AstroForecast.ViewModels` (testable screen logic), `AstroForecast.App` (WinUI; not in the .sln). Data lives in `%LOCALAPPDATA%\AstroForecast`; the evening alert is a Task Scheduler task running `AstroForecast.exe --evening-check`. Windows-only strings go in `windows/Strings/Windows.xcstrings` (all five languages); C# looks strings up by their catalog key. `windows/CHECKLIST-*.md` are the hand-test checklists for testers on a PC.
- `android/`: the Android app (Kotlin, Compose, Material 3; minSdk 26). `core` (Kit port, pure JVM), `viewmodels` (screen logic, StateFlow), `app` (Compose screens, WorkManager evening alert, Glance widgets, adaptive two-pane layout at 840 dp). Android-only strings go in `android/Strings/Android.xcstrings` (all five languages); Compose looks strings up by catalog key through `LocalText`. Deep links use the same `astroforecast://night` scheme. `android/CHECKLIST.md` is the hand-test checklist.
- Engine parity: scoring changes in the Kit must be ported to `windows/AstroForecast.Core` (C#) and `android/core` (Kotlin) in the same commit; regenerate parity fixtures with `swift run --package-path AstroForecastKit ParityExport export windows/Parity` (see `windows/Parity/README.md`).
- Seeing algorithm, coefficients and spot checks: `docs/seeing-algorithm.md`.
- Design spec: `docs/superpowers/specs/2026-12-09-astroforecast-design.md`. v1 plan: `docs/superpowers/plans/2026-12-09-astroforecast-v1.md`.

# Global instructions for Claude

* All files shall be commented in the languages standard comment style.

* All files, where appropriate, should start with the files path relative to the repo root.  For example: 
```
// windows/AstroForecast.Core/Sky/Planets.cs
```

* All files, where appropriate, should then contain a Purpose comment stating the purpose of the files contained in the file.  For example: 
```
// Purpose:
//   Planet positions and when each planet is up during a night.
```

* All files, where appropriate, should contain a license identifier in SPDX format as well as a copyright notice.  Sor example: 
```
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT
```

* All static variables, constants, defines, etc. shall be commented and, where appropriate, should have their valid ranges specified.  For example: 
```
// Specifies the debug level of the foo action. Valid range is 0 to 17
#define DEBUG_LEVEL=3

// File local state
static State localState = {};
```

* All methods and functions shall be documented with their purpose as well as their arguments and return values including valid ranges where appropriate. Exceptions thrown shall also be documented including the conditions underwhich they are thrown. For example, in c# this would look something like this:
```
/// Converts theFoo to a string
/// <param name="theFoo">The foo to convert.  Must be in the range 3 to 7.</param>
/// <returns>The value of <paramRef name="theFoo"> as a string.</returns>
/// <exception cref="ArgumentOutOfRangeException">When theFoo is less than 3 or greater than 7.</exception>
public string FooToString(Foo theFoo){//do something interesting};
```

* Exclude markdown files from the previously mentioned rules.

* When an application includes data pulled from a third party data source appropriate attribution shall be made in the app.
