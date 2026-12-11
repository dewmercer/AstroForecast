# AstroForecast for Android: design

Date: 2026-12-11. Status: approved by the owner, 2026-12-11.

## Intent

The owner wants Astro Forecast for friends and family with Android phones. It answers the same question as the Apple
and Windows apps, "is it worth setting up tonight?", with **the same scores**: when the owner and a friend talk about
a night, their apps must agree. Where Android can't match a feature, do the best it allows.

Distribution: the owner will upload the Mac DMG, the Windows installer and an Android APK to the public GitHub
Releases page when it's time. The APK is for people who choose to sideload it. Google Play may come later, so nothing
here should make that harder.

Third-party code or data is credited in the README and in the app's About screen, naming the author or owner and
the licence.

## Goals

- **A native Android app**: Kotlin, Jetpack Compose, Material 3. It follows the system light/dark theme and uses
  dynamic colour (Material You) on Android 12+, with the app's own colours below that.
- **Feature parity with the Windows app** (which matches the Apple apps minus Apple-only features), as far as
  Android allows:
  - Nights list and night detail: both scores, limiting factors, best windows (with "1 h only"), the hourly grid
    with the same rows as the Mac, dew, the Moon, low confidence for nights 4–7 and "Models disagree".
  - **Adaptive layout**: phone shows the list, tapping a night opens its detail; on a tablet, a foldable open, or
    landscape at expanded width, the list sits beside the detail (as on iPad).
  - Places: current location (rounded to 2 decimals, about 1 km, before any use or storage), saved places by search
    (Open-Meteo geocoding) or coordinates (decimal or DMS), rename, reorder, delete, Bortle class per place, and
    the last viewed place remembered.
  - Settings: temperature, speed and coordinate units (automatic from the locale, or chosen), place-local time or
    UTC, 12/24-hour clock or the device's setting, weather model, ignore the Moon for deep sky.
  - **Evening alert** (off by default): the iPhone's rule — threshold, score choice, 2-hour minimum window, once per
    night, the set time — plus the optional "best night this week" alert.
  - **What's up**: planets, meteor showers and lunar eclipses in the night detail.
  - **Observing log**, kept on the phone.
  - **Share a night**: the Android share sheet, with the Apple text summary and an image of the night.
  - **Home Screen widgets**: a small one (tonight's two ratings for a place) and a medium one (tonight plus the next
    nights), each with the "Same as app" or a fixed place. Tapping opens that night.
  - **About**: version, how it works (the Apple text), data sources, open-source libraries, privacy, source code.
- **The same scores as the other apps**, enforced by the shared parity fixtures (see Score parity).
- **Six languages**: en, fr, de, nl, pt-BR, es, from the existing String Catalogs. Android 13+ per-app language is
  supported.
- **Easy to install**: one APK, with plain instructions for allowing it.

## Non-goals (this version)

- Google Play. The signing setup below keeps the door open.
- Wear OS (the Apple Watch app's counterpart).
- Syncing places, settings or the log with other devices. Android's own backup is used instead (see Storage).
- Lock-screen widgets (most Android phones have none).
- Exact-to-the-minute alerts (see Evening alert).

## Anti-goals

- **Scores that differ from the Kit** for the same forecast data.
- **New data leaving the phone.** The app makes the same Open-Meteo requests with the same rounded coordinates and
  contacts nothing else: no analytics, crash reporting, update checks or Google Play services.
- **An app that feels like a port**: iOS-style navigation, back buttons in the top bar where Android uses the system
  back gesture, or tiny touch targets.
- **A dependency on Google Play services**, so the app also works on phones without Google (Huawei, de-Googled).

## Approaches considered

| | Approach | Trade-off | Decision |
|---|---|---|---|
| A | Kotlin + Compose app with a Kotlin port of the engine, checked against the existing parity fixtures | Most native app, best widgets and background work, small APK. Costs a third engine to keep in step. | **Chosen by the owner** |
| B | .NET for Android reusing the Windows `AstroForecast.Core` and view models | No new engine, but a less native UI, a ~30 MB+ APK, widgets still need native code, and a move off .NET 8 (out of support) | Rejected |
| C | Swift SDK for Android sharing the Kit through JNI, Compose UI | One engine for Apple and Android, but young tooling, a hand-made bridge and the Swift runtime in the APK | Rejected |

## Design

### Repository layout

`android/` in this repo, one Gradle build (Kotlin DSL, version catalog):

- `android/core/`: the engine port, a **pure Kotlin/JVM** module with no Android dependencies, so it builds and tests
  on the Mac with `./gradlew :core:test`. It covers what `windows/AstroForecast.Core` covers: Open-Meteo client,
  decoder, cache and model spread; astronomy (Meeus); seeing, transparency and dew models; scoring; night assembly;
  best windows; tonight summary; the coordinate parser; geocoding; the notification decider (including best night);
  sky (planets, meteor showers, eclipses, deep-sky catalogue); the observing log and log accuracy; widget scheduling
  logic.
- `android/app/`: the Android app (Compose UI, view models, location, WorkManager, widgets, strings).
- `android/Strings/Android.xcstrings`: Android-only strings, in all five languages.

The Kit stays the reference implementation. **A scoring change in Swift is ported to both C# and Kotlin in the same
commit**, and the parity fixtures regenerated. CLAUDE.md gains this rule and the Android commands.

### Score parity

- The Kotlin tests read the **same fixtures** as Windows (`windows/Parity`: `cases.json`, `inputs/`, `expected/`) in
  place. They are not copied. (My call: moving them to a neutral top-level folder would touch Windows CI for no gain.)
- Acceptance is the Windows rule: ratings, windows, limiting factors and notification decisions exact; intermediate
  values within 1e-6. A threshold-straddling hour gets the Windows treatment (replace the fixture hour, note it); the
  Swift engine is not changed for parity.
- The Kit's unit tests are ported where they make sense (the C# port is a useful second reference). Sky and log
  accuracy aren't in the parity fixtures, so their ported unit tests (the Kit's spot checks) are what pin them.
- Time zones: `java.time` with the JDK's tzdb in tests. On devices, the system tzdb (Android updates it through
  system updates).

### The app

- **Navigation:** a single activity. Phone: nights list → night detail (system back returns). Expanded width: list
  and detail side by side (Material 3 adaptive list-detail). Top app bar carries the place picker, Refresh and a menu
  with Log, Settings and About. Pull to refresh on the list.
- **Hourly grid:** a horizontally scrolling table with fixed row labels, the same rows and colours as the Mac, each
  score's best window highlighted, and TalkBack labels per cell (matching the VoiceOver work on Apple).
- **Places:** a screen with drag to reorder, rename, delete, Bortle menu, and "Add place" (search or coordinates).
- **Location:** `android.location.LocationManager` with **coarse** permission only (`ACCESS_COARSE_LOCATION`), rounded
  to 2 decimals. Denied or off: the app works with saved places and offers a link to the app's settings.
- **Settings:** a Material settings screen with the Apple/Windows options.
- **Evening alert:**
  - Uses **WorkManager**: turning the alert on schedules a one-off job for the set time, which reschedules itself
    for the next day each time it runs (and on boot and app update, which WorkManager handles).
  - The job fetches through the cache, applies the rule, posts the notification(s), and records the night key so it
    alerts once per night. If it runs late (Doze, phone off), it still notifies while tonight's good window hasn't
    ended, as the iPhone and Windows do.
  - Timing is "around the set time": Android may delay background work by some minutes to save battery. Exact alarms
    need a special permission that Play restricts, so they aren't used. Settings says so in one line.
  - Android 13+ asks for notification permission when the alert is turned on.
  - Tapping the notification opens that place and night.
  - Which place: the rule's place, or else the last stored current location, as in
    `AstroForecast/App/BackgroundRefresh.swift` (`check`), which also gives the once-per-night key, the best-night
    alert and the refusal to alert on a stale cache. So no background location permission is needed.
- **Widgets:** Jetpack Glance. Refreshed by a periodic WorkManager job (about every 1–2 hours, sharing the forecast
  cache), and after the app refreshes. Configuration activity picks "Same as app" or a saved place. Deep link to the
  night: the same `astroforecast://night?place=…&date=…` scheme as Apple.
- **Share:** the share sheet with the Apple text summary, plus an image of the night rendered from its Compose layout
  and shared through an AndroidX `FileProvider`. If the image proves costly, text-only ships first (as on Windows).
- **Observing log:** a screen listing entries, "New entry" from the night on screen, the Apple log JSON format so
  entries could move between platforms later.
- **Storage:** places, settings, the log and the forecast cache as JSON files in the app's private storage, in the
  Apple/Windows shapes where practical; a 1-hour forecast cache as elsewhere. **Android Auto Backup** is on for
  places, settings and the log (not the cache), so a friend's data survives a new phone or a reinstall, through their
  own Google account backup. PRIVACY.md says so.
- **Localization:** a script, `scripts/xcstrings-to-android.py`, generates `values*/strings.xml` from
  `AstroForecast/Localizable.xcstrings` and `android/Strings/Android.xcstrings` (git-ignored output, generated by the
  Gradle build), converting Apple specifiers to Android ones (`%@`→`%s`, `%lld`→`%d`, positional `%2$@`→`%2$s`,
  `%%` kept), escaping apostrophes and `@`/`?` leads. Like the `.resw` script, it fails on a missing language, a
  specifier mismatch, or (with `--check-sources`) a key used in Kotlin that's in no catalog. Kotlin looks strings up
  by catalog key, as C# does.
- **Units:** automatic from the locale (US → °F, mph; else metric), with the same overrides.

### Packaging, signing and delivery

- **Package name:** `org.davemercer.astroforecast.android`. minSdk 26 (Android 8.0, about 97% of phones in use;
  `java.time` without desugaring), target/compile SDK the latest installed (37).
- **Signing:** Android refuses unsigned APKs, so the release APK is signed with the owner's own key:
  - a release keystore generated once with `keytool`, kept **outside the repo** (`~/.android/astroforecast-release.jks`),
    its passwords in `~/.gradle/gradle.properties`;
  - the release build fails with a clear message if they're missing;
  - the owner is told to **back the keystore up**: losing it means friends can't update in place;
  - the same key can later be enrolled as the Play upload key, or Play can take over app signing.
- **Build:** `cd android && ./gradlew test assembleRelease`, producing `AstroForecast-<version>.apk` (APK signature
  schemes v2 and v3). The release APK is built on the Mac; the key never goes to CI.
- **CI:** `.github/workflows/android.yml` on pushes touching `android/`, `windows/Parity/` or the catalogs: plain-git
  checkout (SHA-256 repo), JDK 21, strings check, `./gradlew test lint assembleDebug`, and the debug APK as an
  artifact.
- **Versioning:** `versionName` is the Apple marketing version (1.0); `versionCode` an integer bumped per release.
- **Installing (README):** download the APK on the phone, open it, allow "Install unknown apps" for the browser or
  Files app when asked, and choose "Install anyway" if Play Protect warns about an unknown developer.

### Third-party credits

Credited in the README (Credits and the Android section) and in the About screen, by name, owner and licence:

- the existing data credits (Open-Meteo CC BY 4.0, CAMS, GeoNames CC BY 4.0, Meeus);
- the libraries the app ships, expected to be: Kotlin standard library and kotlinx (coroutines, serialization) by
  JetBrains, Apache 2.0; AndroidX / Jetpack (Compose, Material 3, Glance, WorkManager, Lifecycle, Navigation, Core)
  by the Android Open Source Project / Google, Apache 2.0.

The final list is whatever the build actually ships; the About list is kept in step with the Gradle dependencies.

### Privacy

PRIVACY.md gains an Android section: the same data and destinations, coarse location only, storage in app-private
storage, Android Auto Backup to the user's own Google account, the background job for the alert and widgets, and
nothing else contacted.

### Testing

- **Engine:** ported unit tests and the parity tests, on the Mac and in CI.
- **App:** JVM unit tests for the view models (place resolution, settings, units, alert scheduling and once-per-night
  rule, widget place choice, deep links) and the strings script's self-test.
- **On the emulator:** the builder runs the app on an Android emulator to check each screen, both themes, a large
  font size, TalkBack labels on the grid, and the tablet layout.
- **Manual,** by the owner on a real phone, with a checklist like the Windows ones (`android/CHECKLIST.md`): install
  from the APK, first-run location prompt, the alert firing, widgets, share, per-app language, update over a
  previous install.
- **Screenshots:** `docs/images/android-*.png` from the emulator, London, en_GB, dark mode, per the existing rule.

## Left to the builder

- Library choices within "AndroidX + kotlinx, no Play services": HTTP (`HttpURLConnection` is enough; a library only
  if it earns its place), JSON (kotlinx.serialization expected), navigation.
- The Gradle, AGP and Kotlin versions (current stable that works with the installed SDK and JDK 21; install JDK 21 if
  JDK 25 isn't supported by the toolchain).
- Exact grid layout and widget designs within the parity goal.
- Whether the share image ships in the first release.

## Source of truth

- The Kit is authoritative for the engine; the C# port is a second reference when the Swift is unclear.
- The Mac/iOS app is the reference for features, wording and the alert flow (`BackgroundRefresh`,
  `NotificationScheduler`); the Windows app shows how those were adapted off Apple.
- The Swift code wins wherever it differs from this document.
