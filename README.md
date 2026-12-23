# Astro Forecast

> **Forthcoming: version 1.2.1.** This version is not released yet. The lists below are kept up to date until it ships, then move into the release notes.
>
> **Added in 1.2.1**
>
> - Automatic Bortle class: new places, and your current location as it moves, get their light-pollution class from lightpollutionmap.info (iPhone, iPad, Mac, Windows and Android). A new setting, on by default, turns it off.
> - Simpler first launch: allow location and the app goes straight to your forecast. Refuse it and the app explains that you add places yourself, starting you off with Rome, Italy.
>
> **Fixed in 1.2.1**
>
> - A night's reason now comes from its best, clearest hours, so a clear hour held back by seeing no longer reads "Cloud 100%" because the rest of the night was cloudy.

**Is it worth setting up tonight?** Astro Forecast is an iPhone, iPad, Apple Watch, Android, Mac and Windows app, with widgets and watch complications (and Windows and Android versions), for home astronomers. It forecasts observing conditions for the next seven nights, wherever you are or for places you save.

**New to the app, or need help?** Read [Using Astro Forecast](USING.md): what the scores mean, how to manage places, what every setting does, and troubleshooting.

## Features

- **Seven-night forecast.** Confidence drops after the third night, and the app marks those nights as low confidence.
- **Hour by hour.** Useful when the clear spell comes before dawn.
- **Your location or saved places.** Search by town or postal code, or enter coordinates in decimal or degrees-minutes-seconds.
- **Observation Windows.** Allows the user to set up to `2` observation windows (e.g. `1900` to `2400` and `0400` to `0600`) that will be used to rate the night. Any conditions outside those windows will be ignored for the nights rating. The default is all night.
- **Ignore Twilight** Allows the user to decide if they want to observe during the twilight hours.  The default is `no`.
- **Consecutive Hours** Allows the user to specify how many consecutive hours will bes used to score the night. For example, if you need 3 consecutive hours to make the night worth it the night will be scored by the average conditions over the period you specify within the observation windows you may have set. If the you need `x` hours but one of your observation windows is less than `x` hours long, that window is ignored got the nights score. The default is `1`
- **Optional evening alert, off by default.** A local notification when tonight reaches your chosen score for planetary, deep sky or either.
- **iPad and Mac.** The nights list sits beside the full hourly detail. The Mac app is native, for Apple silicon Macs running macOS 14 or later. It has no evening alert.
- **Widgets.** Home Screen (small and medium) and Lock Screen (rectangular, circular and inline) widgets on iPhone and iPad, and desktop and Notification Center widgets (small and medium) on the Mac. Tapping one opens that night. A widget set to "Same as app" follows the place you last viewed in the app, including after you tap another widget.
- **Apple Watch and complications.** A watch app shows tonight, the next nights and an hourly list for each night, and watch-face complications (circular, corner, rectangular and inline) show tonight's ratings. It runs on watchOS 10 or later, including the Series 4. The iPhone sends your places and settings to the watch, which fetches the forecast itself. The one-line complication shows ratings as n/5.
- **Your choice of units.** Temperature, speed (wind and jet stream) and coordinates follow your region unless you change them. Times can be shown in the place's local time or UTC, on a 12- or 24-hour clock (or the device's own setting).
- **Your choice of weather model.** Open-Meteo's best match by default, or ECMWF, GFS, ICON, the UK Met Office, Météo-France or GEM; gaps in a model's data are filled from best match.
- **Observing log.** Note what you saw and how the sky really was, next to the forecast, synced through iCloud between iPhone, iPad and Mac.
- **Light pollution.** Give a place its Bortle class and the deep-sky score allows for its sky glow. The app looks the class up for you from [lightpollutionmap.info](https://www.lightpollutionmap.info), for new places and as your current location moves, unless you turn it off in Settings.
- **Best night this week.** The evening alert can also tell you when a night in the coming week beats tonight.
- **What's up.** Each night lists the planets well up in the dark hours, active meteor showers and any lunar eclipse you can see.
- **Share a night.** Send a picture of a night's forecast, with a text summary, from the share button.
- **Languages.** English, French, German, Dutch, Brazilian Portuguese and Spanish.
  
<table>
  <tr>
    <td><img src="docs/images/iphone-forecast.png" width="250" alt="Main screen: tonight's planetary and deep-sky scores above the next nights"></td>
    <td><img src="docs/images/iphone-night.png" width="250" alt="Night detail: both scores and the hourly grid, with each score's best window highlighted"></td>
    <td><img src="docs/images/iphone-settings.png" width="250" alt="Settings: units, time display and clock, ignoring the Moon and the evening alert"></td>
  </tr>
</table>

<img src="docs/images/ipad-split.png" width="400" alt="iPad: the nights list beside a night's hourly detail and what's up">

<img src="docs/images/mac-window.png" width="760" alt="The Mac app: the nights list beside a night's hourly detail">

<img src="docs/images/watch.png" width="250" alt="Apple Watch: tonight's planetary and deep-sky ratings for London">

<img src="docs/images/widgets.png" width="760" alt="Widgets: small and medium Home Screen widgets, and Lock Screen widgets">

Every night gets two scores from 1 (Bad) to 5 (Excellent):

- **Planetary**: how steady the air will be (the "seeing"). Steady air gives sharp views of planets, the Moon and double stars.
- **Deep sky**: clouds, smoke and haze, transparency and darkness, including how bright the Moon is and how long it's up. You can tell it to ignore the Moon, for narrowband imaging or when trees hide it.

Each score names its limiting factor, such as "Cloud 80%", "Turbulent air", "Smoke/haze (AOD 1.2)" or "Moon 78%". It also gives the **best window**: the longest stretch of the night at or near its best. An hourly grid shows everything behind the scores: cloud at three heights, seeing, transparency, smoke and haze (aerosol optical depth), jet stream, wind, temperature, dew point, the Moon, and the hours when dew is likely to form on your optics.

## Windows

There is also a Windows app, for friends without an Apple device. It runs on Windows 10 (version 1809) and Windows 11, on 64-bit Intel and AMD PCs, and has the same forecast, nights list, hourly detail, places, settings, six languages and optional evening alert. It has no widgets.

**Getting it.** The installer isn't published anywhere: ask the person who shared Astro Forecast with you for `AstroForecast-Setup-<version>-x64.exe`. It installs for you alone, with no admin rights, and adds Astro Forecast to the Start menu. Uninstall it from Settings › Apps; it asks whether to keep your places and settings.

**"Windows protected your PC".** Until the installer is code-signed, SmartScreen warns about it the first time. Choose **More info**, then **Run anyway**.

**The evening alert** is a Windows notification. Turning it on adds a task, "Astro Forecast Evening Check", to Task Scheduler, which checks tonight at the time you choose. It only fires while the PC is on and you're signed in; if the PC was off at that time, it fires soon after you sign in, as long as tonight's best window hasn't ended.

The Windows app is C# and WinUI 3 (Windows App SDK). Its forecast engine is a port of the Swift one, checked against it by parity tests. See [Building](#building).

## Android

There is also an Android app, for friends with Android phones and tablets. It runs on Android 8.0 or later and has the same forecast, nights list, hourly detail with What's up, places, settings, observing log, sharing, six languages, an optional evening alert and two Home Screen widgets ("Tonight" and "Next nights"). On tablets and unfolded foldables the nights list and the selected night sit side by side. It has no watch app or Lock Screen widgets, and the observing log stays on the phone (no iCloud).

<table>
  <tr>
    <td><img src="docs/images/android-nights.png" width="250" alt="Android: tonight's planetary and deep-sky scores above the next nights"></td>
    <td><img src="docs/images/android-night.png" width="250" alt="Android night detail: both scores and the hourly grid"></td>
    <td><img src="docs/images/android-settings.png" width="250" alt="Android settings: units, time, score and the evening alert"></td>
  </tr>
</table>

**Getting it.** The app isn't on Google Play. Ask the person who shared Astro Forecast with you for `AstroForecast-<version>.apk` (it's attached to the GitHub release). Open it on your phone; the first time, Android asks you to allow your browser or file manager to **install unknown apps**: allow it, go back and tap **Install**. Updates install the same way, over the top, keeping your places and settings.

**"Unsafe app blocked" or "Scan app".** Google Play Protect may warn about an app it hasn't seen from Play. Choose **More details**, then **Install anyway** (or **Scan app**, then install). The APK is signed with the same key for every release, so updates install over earlier versions.

**The evening alert** is a normal Android notification. Android may hold the check back a little to save battery, so it can arrive a few minutes after the time you choose.

The Android app is Kotlin, Jetpack Compose and Material 3. Its forecast engine is a port of the Swift one, checked against it by the same parity fixtures as the Windows app. See [Building](#building).

## How the forecast works

Weather comes from the [Open-Meteo](https://open-meteo.com) forecast API. Wind and temperature at eight pressure levels, from the ground up to about 12 km, let the app estimate seeing. The estimate draws on:

- jet-stream speed;
- wind shear between altitude layers;
- temperature layering;
- surface wind.

Aerosols come from the Open-Meteo Air Quality API, and they feed into transparency along with humidity and high cloud. Thick wildfire smoke or haze also caps the scores, as cloud does. Sun and Moon positions are computed on the device using Jean Meeus's *Astronomical Algorithms*.

A place's Bortle class caps the deep-sky score, however clear and dark the night, because sky glow from the ground doesn't change with the weather:

| Bortle class | Sky | Best deep-sky rating |
| --- | --- | --- |
| 1–3 | Excellent to rural | Excellent |
| 4 | Rural/suburban transition | Good |
| 5–6 | Suburban | Fair |
| 7–9 | Suburban/urban transition to inner city | Poor |

A place with no Bortle class is left uncapped. When light pollution is what holds a night back, it is named as the limiting factor; on a tie, cloud, haze, moonlight and twilight are named first, as they change from night to night. The planetary score ignores it, since sky glow barely affects bright planets.

The seeing score is a forecast heuristic, not a measurement. The formula, its coefficients and spot checks against 7Timer! and Meteoblue are documented in [docs/seeing-algorithm.md](docs/seeing-algorithm.md).

## Privacy

No accounts, analytics, ads or tracking. Only your location rounded to about 1 km, and any place name you search for, leaves the device. They are used to fetch the forecast, to look up a place's sky brightness on [lightpollutionmap.info](https://www.lightpollutionmap.info) (off in Settings) and to name your current place. Places and settings stay on your device. See [PRIVACY.md](PRIVACY.md).

## Building

Requirements: Xcode with the iOS 17+ and macOS 14+ SDKs, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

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

To run the Mac tests (the Mac build is Apple silicon only, arm64):

```sh
xcodebuild test -project AstroForecast.xcodeproj -scheme AstroForecast \
  -destination 'platform=macOS,arch=arm64'
```

To run the watch tests, on a watchOS 10.5 simulator such as the Series 4:

```sh
xcodebuild test -project AstroForecast.xcodeproj -scheme AstroForecastWatch \
  -destination 'platform=watchOS Simulator,name=Apple Watch Series 4 (44mm)'
```

To build for your own device, set `DEVELOPMENT_TEAM` in `project.yml` to your team.

To build the Mac DMG for a release, run `scripts/make-dmg.sh --version <version>`. It archives the app, exports it with Developer ID signing, builds `build/dmg/AstroForecast-<version>.dmg`, and has Apple notarize and staple it. It notarizes with credentials saved once in the keychain: `xcrun notarytool store-credentials notary --apple-id <Apple ID> --team-id 439DFSB44F`, using an app-specific password from account.apple.com. Then it needs no prompt. `--apple-id` asks for the password instead, and `--skip-notarize` makes a local test run.

To upload the iPhone/iPad app (with the watch app) and the Mac app to App Store Connect for TestFlight and the App Store, run `scripts/app-store-upload.sh`. It uses the Apple account signed in to Xcode. See [docs/app-store.md](docs/app-store.md) for setting up the apps in App Store Connect, the store text, privacy answers and screenshots.

The background evening check uses BGTaskScheduler, which only runs on a real device.

### Windows

The engine and view models build and test anywhere with the [.NET 8 SDK](https://dotnet.microsoft.com/download), including a Mac:

```sh
dotnet test windows/AstroForecast.sln
```

The WinUI app (`windows/AstroForecast.App`) and its installer build only on Windows. The [Windows workflow](.github/workflows/windows.yml) does it on every push and pull request: it tests, generates the string resources, publishes the app unpackaged and self-contained for x64, builds the Inno Setup installer, and uploads `AstroForecast-win-x64.zip` and `AstroForecast-Setup-<version>-x64.exe` as artifacts. To build the app yourself on Windows, generate the strings first:

```sh
python scripts/xcstrings-to-resw.py --out windows/AstroForecast.App/Strings --check-sources windows \
  AstroForecast/Localizable.xcstrings windows/Strings/Windows.xcstrings
dotnet publish windows/AstroForecast.App -c Release -r win-x64 --self-contained -p:Platform=x64 -o publish/AstroForecast
```

**Code signing.** The workflow signs the app's own executable and libraries, the installer and its uninstaller with
Authenticode once a code-signing certificate is stored in the repository's Actions secrets. Use a certificate from a
code-signing authority (OV or EV) or exported from Azure Trusted Signing:

- `WINDOWS_CERT_PFX_BASE64`: the `.pfx` file, base64 (`base64 -i codesign.pfx | pbcopy` on the Mac);
- `WINDOWS_CERT_PASSWORD`: its password.

Add them with `gh secret set WINDOWS_CERT_PFX_BASE64 < codesign.b64` and `gh secret set WINDOWS_CERT_PASSWORD`. Without
them, and on pull requests, the build stays unsigned and the run says so.

### Android

Requirements: JDK 21, the Android SDK (Android Studio installs both) and Python 3, which generates the string resources from the String Catalogs during the build.

```sh
cd android
./gradlew test lint                 # engine, view models and app unit tests, and lint
./gradlew :app:assembleDebug        # debug APK in app/build/outputs/apk/debug/
./gradlew :app:releaseApk           # signed release APK: app/build/dist/AstroForecast-<version>.apk
```

The release build signs with the key named in `android/keystore.properties` (git-ignored; `storeFile`, `storePassword`, `keyAlias`, `keyPassword`) and stops if the file is missing. Keep that keystore and its passwords backed up: every update must be signed with the same key. The [Android workflow](.github/workflows/android.yml) runs the tests and lint and builds a debug APK on every push that touches `android/`.

### Project layout

- `AstroForecastKit/`: the forecast engine. It fetches and caches Open-Meteo data, computes astronomy, runs the seeing, transparency and dew models, scores each night and decides notifications. It imports only Foundation, so future watchOS, macOS and Windows versions can share it.
- `AstroForecast/`: the SwiftUI app for iPhone, iPad and Mac. It handles screens, location, notifications, background refresh, settings and String Catalogs. `AstroForecast/Shared/` is the code the app and the widgets both compile: App Group storage and migration.
- `AstroForecastWidgets/`: the WidgetKit extension (Home Screen, Lock Screen, Mac desktop and Notification Center widgets).
- `AstroForecastWatch/` and `AstroForecastWatchComplications/`: the Apple Watch app and its watch-face complications (watchOS 10.0 or later).
- `windows/`: the Windows app. `AstroForecast.Core` is the C# port of the Kit, kept in step with it by parity tests against fixtures the Swift code exports (`windows/Parity`); `AstroForecast.ViewModels` holds the screens' logic; `AstroForecast.App` is the WinUI 3 app; `installer/` is the Inno Setup script; `Strings/Windows.xcstrings` holds the Windows-only strings.
- `android/`: the Android app. `core` is the Kotlin port of the Kit (pure JVM, checked by the parity fixtures in `windows/Parity`); `viewmodels` holds the screens' logic; `app` is the Compose app, with the evening alert (WorkManager) and the Glance widgets; `Strings/Android.xcstrings` holds the Android-only strings.
- `design/icon/`: the app icon sources (SVG).
- `docs/`: the seeing algorithm, the design spec and the implementation plan.
- `scripts/`: `check-localizations.py` checks that every string has all five translations with matching format specifiers; `check-mac-infoplist.py` checks that the hand-kept Mac Info.plist keeps the shared keys of the iOS one; `xcstrings-to-resw.py` and `xcstrings-to-android.py` turn the String Catalogs into the Windows app's `.resw` and the Android app's `strings.xml` resources.

## Contributing

Issues and pull requests are welcome, especially:

- seeing spot checks from your own observing;
- corrections from native speakers.

## Credits

- Weather data by [Open-Meteo.com](https://open-meteo.com/), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
- Air quality: contains modified Copernicus Atmosphere Monitoring Service information.
- Light pollution: sky brightness from [lightpollutionmap.info](https://www.lightpollutionmap.info), using the World Atlas of Artificial Night Sky Brightness (Falchi et al. 2016, [doi:10.5880/GFZ.1.4.2016.001](https://doi.org/10.5880/GFZ.1.4.2016.001)).
- Place search: Open-Meteo Geocoding API, based on [GeoNames](https://www.geonames.org/) data (CC BY 4.0).
- Sun and Moon positions: algorithms from Jean Meeus, *Astronomical Algorithms*.
- Planet positions: approximate orbital elements by NASA’s Jet Propulsion Laboratory ([JPL](https://ssd.jpl.nasa.gov/planets/approx_pos.html)).
- Meteor shower dates and rates: based on the [International Meteor Organization](https://www.imo.net/) (IMO) calendar.

The Android app is built with these open-source libraries, all under the [Apache License 2.0](https://www.apache.org/licenses/LICENSE-2.0). Its About screen lists them too.

- [Kotlin standard library](https://github.com/JetBrains/kotlin), [kotlinx.coroutines](https://github.com/Kotlin/kotlinx.coroutines), [kotlinx.serialization](https://github.com/Kotlin/kotlinx.serialization) and [JetBrains Java Annotations](https://github.com/JetBrains/java-annotations): JetBrains s.r.o. and contributors.
- [Jetpack Compose](https://developer.android.com/jetpack/compose) (UI, Foundation, Material 3) and [AndroidX](https://developer.android.com/jetpack/androidx) (Core, Activity, Lifecycle, WorkManager, Glance and their support libraries): The Android Open Source Project.
- [Guava ListenableFuture](https://github.com/google/guava): Google LLC.
- [JSpecify annotations](https://jspecify.dev): the JSpecify Authors.

## License

[MIT](LICENSE)
