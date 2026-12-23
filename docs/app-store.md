# TestFlight and the App Store

How to get the iPhone/iPad app (with the Apple Watch app) and the Mac app into TestFlight and onto the App Store.
`scripts/app-store-upload.sh` builds, signs and uploads; App Store Connect does the rest.

## Once: create the apps in App Store Connect

The iPhone/iPad and Mac apps share one bundle id, so they are one app in App Store Connect with two platforms
(a universal purchase: buying or installing on one covers the other). In
[App Store Connect](https://appstoreconnect.apple.com) › Apps › **+** › New App, tick both **iOS** and **macOS** and create:

| Platforms | Name | Bundle ID | SKU |
|---|---|---|---|
| iOS, macOS | Astro Forecast | `org.davemercer.astroforecast` | `astroforecast` |

App names are unique across the store. If "Astro Forecast" is taken, pick a variant such as "Astro Forecast: Seeing"; the
name on the Home Screen stays "Astro Forecast". The watch app needs no record of its own: it ships inside the iOS app.
If a bundle ID is missing from the list, archive once with Xcode (or run the script with `--export-only`) and automatic
signing registers it.

## Each release: upload

```sh
scripts/app-store-upload.sh                    # both platforms; the build number is the date and time
scripts/app-store-upload.sh --platform ios     # or just one
scripts/app-store-upload.sh --testflight-only  # internal testers only; can never go to the store
scripts/app-store-upload.sh --export-only      # build and sign locally, don't upload
scripts/testflight-ios.sh                      # shortcuts: the iPhone/iPad app (with the watch app) ...
scripts/testflight-mac.sh                      # ... or the Mac app; both take the options above
```

An upload is built from committed code only: the script stops if tracked files have uncommitted changes, so a temporary
launch hook (such as a screenshot one) never reaches testers. `--allow-dirty` overrides that.

It signs in with the Apple account in Xcode › Settings › Accounts, so it asks for nothing. For CI or another Mac, use an
App Store Connect API key (Users and Access › Integrations › Team Keys, App Manager role): set `ASC_KEY_PATH`,
`ASC_KEY_ID` and `ASC_ISSUER_ID`. The version is `MARKETING_VERSION` in `project.yml`; raise it for each store release.
Builds within a version just need a higher build number, which the default (yyyymmddHHMM) gives.

## TestFlight

A build appears in App Store Connect › TestFlight about 15 minutes after upload.

- **Internal testers** (up to 100 people on your App Store Connect team): add them under Internal Testing; they get the
  build at once.
- **External testers** (friends and family, up to 10,000, by email or a public link): create a group under External
  Testing and add the build. The first build of each version goes through a short Beta App Review, so fill in Test
  Information (what to test, a contact email) first.

Testers install the **TestFlight** app, then accept the invitation. Builds expire after 90 days.

## The App Store

In the app's page › the version (1.0) › choose the build, fill in what's below, then **Add for Review** and **Submit**.
The watch app is submitted with the iOS app.

### Store text (English)

- **Subtitle** (30 characters): Seeing and deep-sky forecast
- **Promotional text**: Is it worth setting up tonight? Planetary and deep-sky scores for the next seven nights.
- **Keywords** (100 characters): `astronomy,seeing,telescope,stargazing,clear sky,cloud,moon,deep sky,planets,astrophotography`
- **Category**: Weather (secondary: Education). The Mac's category also comes from `LSApplicationCategoryType`.
- **Support URL**: https://github.com/dewmercer/AstroForecast/blob/main/USING.md
- **Privacy policy URL**: https://github.com/dewmercer/AstroForecast/blob/main/PRIVACY.md
- **Copyright**: 2026 Dave Mercer
- **Price**: Free. **Age rating**: answer None to every question (4+).

**Description:**

> Is it worth setting up tonight? Astro Forecast is for home astronomers. It forecasts observing conditions for the
> next seven nights, wherever you are or for places you save.
>
> Every night gets two scores from 1 (Bad) to 5 (Excellent):
>
> • Planetary: how steady the air will be (the "seeing"). Steady air gives sharp views of planets, the Moon and double stars.
> • Deep sky: clouds, smoke and haze, transparency and darkness, including how bright the Moon is and how long it's up.
>
> Each score names what limits it, such as "Cloud 80%", "Turbulent air" or "Moon 78%", and gives the best window: the
> longest stretch of the night at or near its best. An hourly grid shows everything behind the scores: cloud at three
> heights, seeing, transparency, smoke and haze, jet stream, wind, temperature, dew point, the Moon, and the hours when
> dew is likely on your optics. "What's up" lists the planets, meteor showers, eclipses and bright deep-sky objects for
> the night.
>
> Also: Home Screen and Lock Screen widgets, an Apple Watch app with complications, an optional evening alert when
> tonight looks good, an observing log, and six languages. No accounts, ads or tracking.
>
> Weather data by Open-Meteo.com. Light pollution data by lightpollutionmap.info.

For the Mac app, change the "Also:" paragraph to: "Also: desktop and Notification Center widgets, an observing log,
and six languages. No accounts, ads or tracking." (The Mac has no watch app, Lock Screen widgets or evening alert.)

The store text can be translated per language in App Store Connect; the app itself already has French, German, Dutch,
Brazilian Portuguese and Spanish.

### App Privacy (the "nutrition label")

Apple counts data as collected only if it leaves the device and is kept for longer than it takes to answer the
request. The app sends only coordinates rounded to about 1 km and place searches to Open-Meteo to fetch the forecast,
coordinates rounded to about 1 km to lightpollutionmap.info for a place's sky brightness (the Settings switch "Set
Bortle class automatically" turns that off), and the developer receives nothing (see PRIVACY.md). The usual answer is therefore **Data Not Collected**, which
matches the privacy manifests (`PrivacyInfo.xcprivacy`). If you'd rather be conservative, declare **Coarse Location**,
used for **App Functionality**, **not linked** to the user, **not used for tracking**.

### Review notes

> Astro Forecast needs no account. On first launch it asks for location (When In Use) to forecast where you are;
> declining is fine: the app explains that places are added by hand and starts with Rome, and a place can be added by searching (try "London"). The evening alert (Settings › Evening alert)
> sends a local notification at a chosen time when tonight's score is good enough; it uses Background App Refresh.
> Forecast data comes from the Open-Meteo API. A place's light pollution class is looked up on lightpollutionmap.info
> (Settings › Set Bortle class automatically, on by default).

### Screenshots

All in `screenshots/` (en-GB, 24-hour, dark mode; London, except the iPhone shots, which use Moab, Utah):

| Device | Size (pixels) | Files |
|---|---|---|
| iPhone 6.3" (iPhone 17) | 1206 × 2622 | `screenshots/iphone/iphone-{list,night,settings}.png` |
| iPad 13" (iPad Pro 13-inch (M5)) | 2064 × 2752 | `screenshots/ipad/ipad-{list,night,settings}.png` |
| Mac | 2880 × 1800 | `screenshots/mac/mac-{list,night}.png` |
| Apple Watch (Series 4, 44 mm) | 368 × 448 | `screenshots/watch/watch-{tonight,nights,sky,hours}.png` |

Smaller iPhone and iPad sizes are scaled from these. Retake them with the CLAUDE.md screenshot rules when the screens change.

### App previews

App preview videos (Moab, Utah; H.264 High 4.0, 30 fps, about 11 Mbps, silent 256 kbps stereo AAC track). Apple
accepts no app previews for Apple Watch.

| Device | Size (pixels) | Length | File |
|---|---|---|---|
| iPhone with Dynamic Island (iPhone 17) | 886 × 1920 | 23 s | `screenshots/iphone/iphone-preview.mp4` |
| iPad 13" (iPad Pro 13-inch (M5)) | 1200 × 1600 | 23 s | `screenshots/ipad/ipad-preview.mp4` |
| Mac | 1920 × 1080 | 19 s | `screenshots/mac/mac-preview.mp4` |

### Header and search results (iOS 27 and later)

`screenshots/header/header-universal.png` is the universal creative asset (5244 × 2950 PNG, no alpha): a woman at her
telescope under a clearing sky, with no text or app screen. The woman and telescope sit inside Apple's art safe area
(1402 × 962 at x 1921, y 660). Upload it on the Header tab and turn on "Use header asset in search results".

For older iOS, where search results show the first screenshots, `screenshots/iphone/iphone-hero-6.9in.png`
(1320 × 2868) and `screenshots/iphone/iphone-hero.png` (1206 × 2622) put the same scene above the app in a phone
frame. Drag them first in the 6.9" and 6.3" screenshot slots.

## What's already set up in the project

- Privacy manifests for the app and the widgets (`AstroForecast/PrivacyInfo.xcprivacy`,
  `AstroForecastWidgets/PrivacyInfo.xcprivacy`): no tracking, no data collected, UserDefaults (reasons CA92.1 and
  1C8F.1, for the App Group).
- `ITSAppUsesNonExemptEncryption` = NO in the iOS, watch and Mac Info.plists (HTTPS only), so uploads skip the export
  compliance questions.
- The Mac app is sandboxed with the hardened runtime, as the Mac App Store requires, and has an app category.
- Automatic signing makes the App Store profiles and certificates (Apple Distribution, Mac Installer Distribution) as
  needed.
