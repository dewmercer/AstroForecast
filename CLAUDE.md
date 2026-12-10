# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project status

AstroForecast is an iPhone, iPad and Mac app (iOS 17+ and macOS 14+, SwiftUI; a split view on iPad at regular width; the Mac build is native Apple silicon only, arm64) with Home Screen, Lock Screen and Mac desktop widgets. It forecasts astronomy observing conditions from Open-Meteo data: a planetary score (seeing) and a deep-sky score (cloud, transparency, darkness) per night, with an optional evening notification. v1 is feature complete. Bundle id `org.davemercer.astroforecast`.

## Commands

```sh
# Kit (Foundation-only Swift package, runs on macOS)
cd AstroForecastKit && swift test
cd AstroForecastKit && swift test --filter SeeingModelTests   # one suite (Swift Testing)

# App: AstroForecast.xcodeproj is generated from project.yml and git-ignored, so generate it first
xcodegen generate
xcodebuild test -project AstroForecast.xcodeproj -scheme AstroForecast \
  -destination 'platform=iOS Simulator,name=iPhone 17e' -quiet
# Mac (native Apple silicon)
xcodebuild test -project AstroForecast.xcodeproj -scheme AstroForecast \
  -destination 'platform=macOS,arch=arm64'
# The hand-kept Mac Info.plist must keep the shared keys of the generated iOS one (run xcodegen generate first)
python3 scripts/check-mac-infoplist.py
python3 scripts/check-mac-infoplist.py --self-test
# iPad layout (split view at regular width): build or run on 'platform=iOS Simulator,name=iPad Pro 11-inch (M5)'

# Localization: every key must have fr, de, nl, pt-BR and es with matching format specifiers
python3 scripts/check-localizations.py AstroForecast/Localizable.xcstrings AstroForecast/InfoPlist.xcstrings
python3 scripts/check-localizations.py --self-test
```

BGTaskScheduler does not run in the Simulator, so the background evening check can only be exercised on a device.

README screenshots live in `docs/images/`: iPhone and iPad screens, `mac-window.png` and `widgets.png`. Retake them, in English, iPhone 17 Pro Max and iPad Pro 11-inch (M5) simulators, dark mode, whenever a change alters what they show. The Mac window is a window-only capture (`screencapture -l`) of a Debug build, dark mode. The widgets image is rendered from the real widget views. Use London as the place in every shot (`xcrun simctl location <device> set 51.5072,-0.1276` in the simulators), never your real location. Never commit the temporary launch hooks used to take them.

Signing is automatic with team 439DFSB44F (`CODE_SIGN_STYLE` and `DEVELOPMENT_TEAM` in `project.yml`).

## Architecture

- `AstroForecastKit/`: local Swift package with Open-Meteo fetching and caching, astronomy (Meeus), the seeing, transparency and dew models, scoring, night assembly and the notification rule. It imports Foundation only (no UIKit, SwiftUI, CoreLocation, UserNotifications or BackgroundTasks) so watchOS, macOS and a later Windows port can reuse it.
- `AstroForecast/`: the iOS app. It owns platform concerns: SwiftUI screens, view models, location, notifications, background refresh, settings and String Catalogs (`Localizable.xcstrings`, `InfoPlist.xcstrings`).
- `AstroForecastWidgets/`: the iOS widget extension (Home Screen small and medium; Lock Screen rectangular, circular and inline). It compiles `AstroForecast/Shared`, the display helpers it needs and the same `Localizable.xcstrings`, and reads places and settings from the App Group read-only.
- `AstroForecastWidgets/`: the WidgetKit extension. Home Screen (small, medium) and Lock Screen (rectangular, circular, inline) widgets on iOS; desktop and Notification Center (small, medium) on the Mac, where the Score option is hidden. It compiles `AstroForecast/Shared/` and a few display helpers, and reads places and settings from the App Group.
- `AstroForecast/Shared/`: code compiled into both the app and the widgets: App Group access, the places snapshot, shared settings, the one-time copy-only migration into the group, and widget reloading.
- App Group ids: iOS `group.org.davemercer.astroforecast`; macOS `439DFSB44F.org.davemercer.astroforecast` (team-prefixed).
- Deep links: `astroforecast://night?place=…&date=…`, used by the widgets.
- Mac: the Mac build uses the hand-kept `AstroForecast/Info-macOS.plist` (the iOS one is generated from `project.yml`); `scripts/check-mac-infoplist.py` catches drift. It has no evening alert. The app icon sources are in `design/icon/`.
- Seeing algorithm, coefficients and spot checks: `docs/seeing-algorithm.md`.
- Design spec: `docs/superpowers/specs/2026-12-09-astroforecast-design.md`. v1 plan: `docs/superpowers/plans/2026-12-09-astroforecast-v1.md`.
