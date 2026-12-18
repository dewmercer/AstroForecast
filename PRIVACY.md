# Privacy Policy

**Astro Forecast**
Last updated: December 18, 2026

Astro Forecast forecasts observing conditions for home astronomy. This policy
explains what the app handles, where it goes and what stays on your
device.

**The short version:** we don't collect any information about you. There is
no account, no server of ours, no analytics, no advertising, no tracking and
no third-party SDK. The app talks directly to Open-Meteo for weather data, to
lightpollutionmap.info for a place's sky brightness (the iPhone, iPad and Mac
apps, unless you turn that off in Settings) and to Apple to name your current
place, and nothing it sends reaches us.

## Information we collect

None. The developer of Astro Forecast does not receive, collect, store or have
access to any of your information, including your location or the places you
save.

## Your location

The app asks for your location with **When In Use** permission only, so it
can forecast where you are. The precise location is used on your device. Only
coordinates rounded to 2 decimal places (about 1 km) leave it, to:

- **Open-Meteo**, to fetch the forecast and air-quality data for that spot;
- **lightpollutionmap.info** (iPhone, iPad and Mac), to look up the sky
  brightness at a place and so its Bortle class, when "Set Bortle class
  automatically" is on, which it is by default; turn it off in Settings to stop
  these requests;
- **Apple**, through the system's reverse-geocoding service, to show the name
  of the place you are in.

If you don't grant permission, you can still search for and save places.

## Services the app connects to

The app fetches data directly from these services. Each receives only what it
needs to answer the request, along with your device's IP address, as with any
internet request. Their own privacy policies apply to what they receive.

| Service | What it's used for | What it receives |
|---|---|---|
| [Open-Meteo](https://open-meteo.com) Forecast and Air Quality APIs | Weather and aerosol forecasts | Coordinates rounded to 2 decimal places |
| [Open-Meteo](https://open-meteo.com) Geocoding API | Place search | The text you type in the search box, and your language |
| [lightpollutionmap.info](https://www.lightpollutionmap.info) (iPhone, iPad and Mac) | A place's sky brightness, for its Bortle class; off with "Set Bortle class automatically" | Coordinates rounded to 2 decimal places, and the app's API key |
| Apple (reverse geocoding) | The name of your current place | Coordinates rounded to 2 decimal places |

The app adds no name, account or device identifier to these requests. See
[Open-Meteo's terms and privacy policy](https://open-meteo.com/en/terms),
[lightpollutionmap.info's help page](https://www.lightpollutionmap.info/help.html) and
[Apple's privacy policy](https://www.apple.com/legal/privacy/).

## Information stored on your device

- **Your places:** the places you save, and your last current location
  (rounded to 2 decimal places).
- **Your settings:** units, time display and clock, the evening alert, and the Moon
  option.
- **A forecast cache**, so the app opens quickly and still shows the last
  forecast when you are offline.

All three are kept in an app-group container on the device, shared with the
app's widgets. The widgets fetch the same forecast in the background, with the
same rounded coordinates, and share the cache.

If you have an Apple Watch, the iPhone sends your places (rounded to 2
decimal places) and settings to your paired watch, which fetches the same
forecast with the same rounded coordinates.

None of this leaves your devices: your iPhone, iPad or Mac, and your paired
watch. On iPhone and iPad, deleting the app removes it. On a Mac, it stays in
the app's containers in your Library folder (`~/Library/Containers` and
`~/Library/Group Containers`) until you remove them.

## Notifications and background refresh

The evening alert is a local notification, created on your device. There is
no push server. When the alert is on, iOS may run a background check that
fetches the forecast for the alert's place, or your last current location, in
the same way as above.

## Windows

The Windows app handles the same information in the same way, with these
differences:

- **Location.** It uses Windows location services, only if location access is
  on for desktop apps. Coordinates are rounded to 2 decimal places before
  they are used or stored. It doesn't look up the name of your current place,
  so it contacts no service other than Open-Meteo: only the forecast,
  air-quality and geocoding requests in the table above.
- **Storage.** Places, settings and the forecast cache are JSON files in
  `%LOCALAPPDATA%\AstroForecast` on your PC. Uninstalling asks whether to
  delete them; by default they are kept.
- **The evening alert.** Turning it on adds a task, "Astro Forecast Evening
  Check", to Windows Task Scheduler, under your account. Once a day it runs
  the app without a window, fetches the forecast for the alert's place in the
  same way as above, and may show a local Windows notification. Turning the
  alert off, or uninstalling, removes the task.

## Android

The Android app handles the same information in the same way, with these
differences:

- **Location.** It asks for approximate location only (Android's "coarse"
  location, about 1–3 km), once, on first launch. Coordinates are rounded to 2
  decimal places before they are used or stored. It doesn't look up the name
  of your current place, so it contacts no service other than Open-Meteo: only
  the forecast, air-quality and geocoding requests in the table above. If you
  don't allow location, you can still search for and save places.
- **Storage.** Places, settings, the observing log and the forecast cache are
  files in the app's private storage on your phone, which other apps can't
  read. Uninstalling the app deletes them.
- **Backup.** If Android backup is on, your places, settings and observing log
  (not the forecast cache) are included in your phone's backup to your own
  Google account, so they come back on a new phone. The developer can't see
  that backup.
- **Background work.** The evening alert and the Home Screen widgets use
  Android's WorkManager to fetch the forecast in the background, in the same
  way as above: once a day for the alert, if it's on, and about every 2 hours
  while a widget is on your Home Screen. The alert is a local notification;
  nothing is sent to a notification server.
- **Sharing.** Sharing a night hands its text and picture to the app you pick;
  nothing is sent until you send it there.

## Children

The app is not directed at children and collects no information from anyone,
including children.

## Changes to this policy

If this policy changes, the updated version will be published at the same
address with a new date at the top. The file's history on GitHub shows every
change.

## Contact

Questions about this policy: open an issue at
[github.com/dewmercer/AstroForecast/issues](https://github.com/dewmercer/AstroForecast/issues).
