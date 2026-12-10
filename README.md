# AstroForecast

**Is it worth setting up tonight?** AstroForecast is an iPhone and iPad app for home astronomers. It forecasts observing conditions for the next seven nights, wherever you are or for places you save.

<table>
  <tr>
    <td><img src="docs/images/iphone-forecast.png" width="250" alt="Main screen: tonight's planetary and deep-sky scores above the next nights"></td>
    <td><img src="docs/images/iphone-night.png" width="250" alt="Night detail: both scores and the hourly grid, with each score's best window highlighted"></td>
    <td><img src="docs/images/iphone-settings.png" width="250" alt="Settings: units, time display, ignoring the Moon and the evening alert"></td>
  </tr>
</table>

<img src="docs/images/ipad-split.png" width="760" alt="iPad in landscape: the nights list beside tonight's hourly detail">

Every night gets two scores from 1 (Bad) to 5 (Excellent):

- **Planetary**: how steady the air will be (the "seeing"). Steady air gives sharp views of planets, the Moon and double stars.
- **Deep sky**: clouds, smoke and haze, transparency and darkness, including how bright the Moon is and how long it's up. You can tell it to ignore the Moon, for narrowband imaging or when trees hide it.

Each score names its limiting factor, such as "Cloud 80%", "Turbulent air", "Smoke/haze (AOD 1.2)" or "Moon 78%". It also gives the **best window**: the longest stretch of the night at or near its best. An hourly grid shows everything behind the scores: cloud at three heights, seeing, transparency, smoke and haze (aerosol optical depth), jet stream, wind, temperature, dew point, the Moon, and the hours when dew is likely to form on your optics.

## Features

- **Seven-night forecast.** Confidence drops after the third night, and the app marks those nights as low confidence.
- **Hour by hour.** Useful when the clear spell comes before dawn.
- **Your location or saved places.** Search by town or postal code, or enter coordinates in decimal or degrees-minutes-seconds.
- **Optional evening alert, off by default.** A local notification when tonight reaches your chosen score for planetary, deep sky or either.
- **iPad.** The nights list sits beside the full hourly detail.
- **Your choice of units.** Temperature, speed (wind and jet stream) and coordinates follow your region unless you change them. Times can be shown in the place's local time or UTC.
- **Languages.** English, French, German, Dutch, Brazilian Portuguese and Spanish.

## How the forecast works

Weather comes from the [Open-Meteo](https://open-meteo.com) forecast API. Wind and temperature at eight pressure levels, from the ground up to about 12 km, let the app estimate seeing. The estimate draws on:

- jet-stream speed;
- wind shear between altitude layers;
- temperature layering;
- surface wind.

Aerosols come from the Open-Meteo Air Quality API, and they feed into transparency along with humidity and high cloud. Thick wildfire smoke or haze also caps the scores, as cloud does. Sun and Moon positions are computed on the device using Jean Meeus's *Astronomical Algorithms*.

The seeing score is a forecast heuristic, not a measurement. The formula, its coefficients and spot checks against 7Timer! and Meteoblue are documented in [docs/seeing-algorithm.md](docs/seeing-algorithm.md).

## Privacy

No accounts, analytics, ads or tracking. Only your location rounded to about 1 km, and any place name you search for, leaves the device. They are used to fetch the forecast and to name your current place. Places and settings stay on your device. See [PRIVACY.md](PRIVACY.md).

## Building

Requirements: Xcode with the iOS 17+ SDK, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
# Forecast engine (Foundation-only Swift package; tests run on macOS)
cd AstroForecastKit && swift test

# App: the Xcode project is generated from project.yml
xcodegen generate
open AstroForecast.xcodeproj
```

To run the app tests from the command line:

```sh
xcodebuild test -project AstroForecast.xcodeproj -scheme AstroForecast \
  -destination 'platform=iOS Simulator,name=iPhone 17e'
```

To build for your own device, set `DEVELOPMENT_TEAM` in `project.yml` to your team.

The background evening check uses BGTaskScheduler, which only runs on a real device.

### Project layout

- `AstroForecastKit/`: the forecast engine. It fetches and caches Open-Meteo data, computes astronomy, runs the seeing, transparency and dew models, scores each night and decides notifications. It imports only Foundation, so future watchOS, macOS and Windows versions can share it.
- `AstroForecast/`: the SwiftUI app. It handles screens, location, notifications, background refresh, settings and String Catalogs.
- `docs/`: the seeing algorithm, the design spec and the implementation plan.
- `scripts/check-localizations.py`: checks that every string has all five translations with matching format specifiers.

## Contributing

Issues and pull requests are welcome, especially:

- seeing spot checks from your own observing;
- corrections from native speakers. All translations are machine drafts awaiting review.

## Credits

- Weather data by [Open-Meteo.com](https://open-meteo.com/), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
- Air quality: contains modified Copernicus Atmosphere Monitoring Service information.
- Place search: Open-Meteo Geocoding API, based on [GeoNames](https://www.geonames.org/) data (CC BY 4.0).
- Sun and Moon positions: algorithms from Jean Meeus, *Astronomical Algorithms*.

## License

[MIT](LICENSE)
