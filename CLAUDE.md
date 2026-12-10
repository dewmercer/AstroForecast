# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project status

AstroForecast is an iPhone and iPad app (iOS 17+, SwiftUI; a split view on iPad at regular width) that forecasts astronomy observing conditions from Open-Meteo data: a planetary score (seeing) and a deep-sky score (cloud, transparency, darkness) per night, with an optional evening notification. v1 is feature complete. Bundle id `org.davemercer.astroforecast`.

## Commands

```sh
# Kit (Foundation-only Swift package, runs on macOS)
cd AstroForecastKit && swift test
cd AstroForecastKit && swift test --filter SeeingModelTests   # one suite (Swift Testing)

# App: AstroForecast.xcodeproj is generated from project.yml and git-ignored, so generate it first
xcodegen generate
xcodebuild test -project AstroForecast.xcodeproj -scheme AstroForecast \
  -destination 'platform=iOS Simulator,name=iPhone 17e' -quiet
# iPad layout (split view at regular width): build or run on 'platform=iOS Simulator,name=iPad Pro 11-inch (M5)'

# Localization: every key must have fr, de, nl, pt-BR and es with matching format specifiers
python3 scripts/check-localizations.py AstroForecast/Localizable.xcstrings AstroForecast/InfoPlist.xcstrings
python3 scripts/check-localizations.py --self-test
```

BGTaskScheduler does not run in the Simulator, so the background evening check can only be exercised on a device.

README screenshots live in `docs/images/`. Retake them, in English, iPhone 17 Pro Max and iPad Pro 11-inch (M5) simulators, dark mode, whenever a change alters what they show. Never commit the temporary launch hooks used to take them.

Signing is automatic with team 439DFSB44F (`CODE_SIGN_STYLE` and `DEVELOPMENT_TEAM` in `project.yml`).

## Architecture

- `AstroForecastKit/`: local Swift package with Open-Meteo fetching and caching, astronomy (Meeus), the seeing, transparency and dew models, scoring, night assembly and the notification rule. It imports Foundation only (no UIKit, SwiftUI, CoreLocation, UserNotifications or BackgroundTasks) so watchOS, macOS and a later Windows port can reuse it.
- `AstroForecast/`: the iOS app. It owns platform concerns: SwiftUI screens, view models, location, notifications, background refresh, settings and String Catalogs (`Localizable.xcstrings`, `InfoPlist.xcstrings`).
- `AstroForecastWidgets/`: the iOS widget extension (Home Screen small and medium; Lock Screen rectangular, circular and inline). It compiles `AstroForecast/Shared`, the display helpers it needs and the same `Localizable.xcstrings`, and reads places and settings from the App Group read-only.
- Seeing algorithm, coefficients and spot checks: `docs/seeing-algorithm.md`.
- Design spec: `docs/superpowers/specs/2026-12-09-astroforecast-design.md`. v1 plan: `docs/superpowers/plans/2026-12-09-astroforecast-v1.md`.
