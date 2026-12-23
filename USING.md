# Using Astro Forecast

Astro Forecast answers one question for people with a telescope, binoculars or a camera: **is it worth setting up tonight?**

This is the user guide and support page for the iPhone, iPad, Mac and Apple Watch app. The Windows and Android apps work the same way, with a few [differences](#windows-and-android).

**Need help?** Check [Troubleshooting](#troubleshooting), then [open an issue on GitHub](https://github.com/dewmercer/AstroForecast/issues) to report a problem, ask a question or suggest a feature. Issues are public, so leave out anything private, such as your exact location.

## Contents

- [What the app does](#what-the-app-does)
- [Reading the forecast](#reading-the-forecast)
- [Planetary or deep sky: what matters for each](#planetary-or-deep-sky-what-matters-for-each)
- [How the forecast is made](#how-the-forecast-is-made)
- [Places](#places)
- [Settings](#settings)
- [Widgets and Apple Watch](#widgets-and-apple-watch)
- [Observing log and sharing](#observing-log-and-sharing)
- [Windows and Android](#windows-and-android)
- [Troubleshooting](#troubleshooting)
- [Privacy and data sources](#privacy-and-data-sources)

## What the app does

For tonight and the six nights after it, at your location or any place you save, the app gives two scores from 1 to 5:

- **Planetary**, for the Moon, planets and double stars.
- **Deep sky**, for galaxies, nebulae and star clusters.

| Score | Rating |
| --- | --- |
| 5 | Excellent |
| 4 | Good |
| 3 | Fair |
| 2 | Poor |
| 1 | Bad |

There are two scores because the two kinds of observing need different skies. A night with a bright Moon and steady air can be excellent for Jupiter and hopeless for a faint galaxy.

<img src="docs/images/iphone-forecast.png" width="280" alt="The main screen: tonight's planetary and deep-sky scores, with the next nights below">

## Reading the forecast

### The list of nights

Tonight is at the top, with the next nights below. Each score shows:

- **Its rating**, as coloured dots. Tonight's card also spells it out.
- **What is holding it back**, such as "Cloud 80%", "Jet stream 121 mph" or "Moon 78%". When nothing is, it says "Clear and steady" or "Clear and dark".
- **The best window** (on tonight's card and in each night's detail): the hours the score comes from.

"Dark 17:55–05:51" is when the sky is fully dark, with the Sun more than 18° below the horizon. Near midsummer at higher latitudes that may never happen, and the app says so.

**Low confidence** marks nights that are too far ahead to rely on, and the less certain score is faded. That starts with the third night for the planetary score and the fourth for deep sky. **Models disagree** means that three major weather models give very different cloud forecasts for that night, so check again nearer the time.

### A night in detail

Tap a night to see it hour by hour, from sunset to sunrise. On iPad and Mac, the detail sits beside the list.

<img src="docs/images/iphone-night.png" width="280" alt="A night's detail: both scores above a grid of hourly conditions">

- **Framed columns** are the hours the scores came from, and each score's own hours are highlighted.
- **Shaded columns** are twilight.
- If you set [observation windows](#observing), a **bar** marks the hours inside them and the other hours are dimmed.

| Row | What it tells you |
| --- | --- |
| Planetary, Deep sky | Each hour's score, 1 to 5 |
| Cloud | Total cloud cover |
| Low, Mid, High cloud | Cloud at each height. Thin high cloud may still let planets through |
| Seeing | How steady the air is, 1 to 5. Tap a value for its likely range in arcseconds (smaller is sharper) |
| Transparency | How clear the air is, 1 to 5 |
| Haze (AOD) | Smoke, dust and haze, as aerosol optical depth. Near 0 is clean air. From 0.5 it limits the deep-sky score |
| Jet | Wind speed high in the atmosphere, a major cause of poor seeing |
| Wind | Wind speed near the ground |
| Temp, Dew point | When these two are close, expect dew |
| Moon alt., Moon lit | How high the Moon is and how much of it is lit. A dash means it is below the horizon |
| Dew on optics | A drop marks hours when dew is likely on your optics: the air is within 2.5 °C (4.5 °F) of its dew point and there is little wind |

Below the grid, **What's up** lists planets that climb at least 10° up while it is dark, up to ten of the brightest deep-sky objects that reach 30°, active meteor showers, and any lunar eclipse you can see.

## Planetary or deep sky: what matters for each

An hour is only as good as its worst condition. The app rates each condition separately and **the lowest one sets the score**. Perfectly steady air can't rescue a cloudy hour.

| Condition | Planetary | Deep sky |
| --- | --- | --- |
| Cloud | **Decisive** | **Decisive** |
| Seeing (steady air) | **Dominant** | Not used |
| Moonlight | Not used | **Dominant** |
| Darkness (twilight) | Matters only soon after sunset and before sunrise | **Dominant** |
| Light pollution | Not used | **Sets an upper limit** |
| Transparency | Minor | **Important** |
| Smoke and haze | Only when thick | **Important** |

### Planetary: steady air

Planets are bright but tiny. Moonlight and city lights hardly affect them. What ruins the view is turbulence, which makes the image shimmer and blur at high magnification. Astronomers call this steadiness **seeing**. On a clear night it usually decides the planetary score.

The app lowers its seeing estimate for:

- **a fast jet stream**, above about 25 m/s (90 km/h or 56 mph). This can cost the most;
- **wind shear**, where wind speed or direction changes sharply with height. The app calls this "Turbulent air";
- **gusty wind near the ground**, above about 5 m/s (18 km/h or 11 mph);
- **rapid cooling**, when the temperature falls more than 2 °C (3.6 °F) in an hour.

You can often observe planets in twilight. The score is only held down while the Sun is less than 6° below the horizon.

### Deep sky: clear, dark skies

Galaxies and nebulae are faint and spread out, so anything that brightens the sky or dims their light hides them.

- **Moonlight.** While the Moon is up, a crescent costs up to about one step, a half Moon two and a nearly full Moon four. Once it sets, the penalty goes.
- **Twilight.** The best score needs the Sun at least 18° below the horizon. On summer nights when it never gets 12° below, deep sky is Bad all night.
- **Transparency.** Damp air, thin high cloud, haze and poor visibility all dim faint objects.
- **Smoke and haze.** From an AOD of 0.5 the score is at most Poor, and from 1.0 it is Bad. (For planets, the limit is Poor from 1.0.)
- **Light pollution.** Your place's [Bortle class](#light-pollution-bortle-class) limits the score, however good the weather.

The app doesn't use seeing for the deep-sky score. If you photograph small galaxies or planetary nebulae at long focal lengths, check the Seeing row too.

### Cloud limits both

| Total cloud | Best possible score |
| --- | --- |
| Under 25% | Excellent |
| 25–49% | Fair |
| 50–79% | Poor |
| 80% or more | Bad |

## How the forecast is made

1. **Weather.** The app downloads an hourly forecast from [Open-Meteo](https://open-meteo.com), which gathers forecasts from national weather services. It includes cloud at three heights, wind, temperature and humidity near the ground, and conditions at several heights up to about 12 km.
2. **Smoke and haze.** Aerosol forecasts come from the Copernicus Atmosphere Monitoring Service, through Open-Meteo. They cover about five days, so the last nights show a dash in the Haze row.
3. **Sun and Moon.** Their positions are calculated on your device for the place you chose.
4. **Each hour is scored** from its seeing, transparency, cloud, darkness and light pollution, as described above.
5. **Each night is scored** from its best run of hours: normally the best stretch of two hours or more, or a single hour when it is clearly better than the rest. You can change how this works under [Observing](#observing).

The app checks for new data when you open it, if its forecast is more than an hour old. To refresh sooner, pull down on the list on iPhone or iPad, or press the refresh button (⌘R) on iPad or Mac. A manual refresh does nothing if the forecast is under 10 minutes old.

**How far to trust it.** Seeing is an estimate made from forecast winds and temperatures, not a measurement. The app can't know about heat rising from nearby roofs, a telescope that hasn't cooled down, or fog in your valley. Treat a score as a guide to which nights deserve a look, and check the sky before a long drive. The formulas and how they were tested are in [the seeing algorithm notes](docs/seeing-algorithm.md).

## Places

Tap the **place name** at the top of the screen to switch place, add one or manage your list. On iPad it is above the list of nights, and on Mac it is in the toolbar.

### Use your current location

The app asks for your location the first time you open it. If you allow it, your current location heads the list and updates when you open the app. The **arrow button** takes you back to it from any other place.

Location is optional. If you say no, add places by hand. If the app starts you off with Rome, Italy, you can delete it once you have added your own place.

To allow location later, press the arrow button and the app opens the system settings.

### Add a place

1. Tap the place name, then **Add a place**. On Mac you can also choose File › New Place… (⌘N).
2. Type a town, a postal code or coordinates.
3. Pick a search result. For coordinates, give the place a name if you like, then tap **Use coordinates**.

Coordinates are useful for a dark site with no address. Latitude comes first unless you use N, S, E or W. All of these work:

- `48.86, 2.35`
- `-33.87, 151.21` (minus for south or west)
- `51°30'26"N 0°07'39"W`
- `40° 26.767' N 79° 58.933' W`

If you add somewhere within about 1 km of a place you already saved, the app switches to that one instead of making a duplicate.

### Rename, reorder or delete a place

Tap the place name, then **Manage places…**

| To | iPhone and iPad | Mac |
| --- | --- | --- |
| Rename | Tap the place | Double-click it |
| Move it up or down the list | Tap **Edit**, then drag its handle | Drag it |
| Delete | Swipe left, then tap **Delete** | Select it and press Delete, or Control-click it |

- **Edit** appears once you have at least two saved places.
- Deleting happens at once, with no undo, but you can add the place again.
- You can't rename, move or delete your current location. To remove it, turn off location access for the app in your device's settings. The last known location may stay in the list.
- If your [evening alert](#evening-alert) was for a place you delete, it switches to your current location.

### Change a place's position

A saved place's coordinates can't be edited. Add a new place with the right coordinates, then delete the old one. If the two are less than about 1 km apart, delete the old one first.

### Light pollution (Bortle class)

The **Bortle scale** rates how dark a site is, from 1 (the darkest) to 9 (an inner city). It limits the deep-sky score and has no effect on the planetary score:

| Bortle class | Typical sky | Best possible deep-sky score |
| --- | --- | --- |
| 1–3 | Dark site to rural | Excellent |
| 4 | Edge of the suburbs | Good |
| 5–6 | Suburban | Fair |
| 7–9 | Edge of the city to inner city | Poor |
| Not set | Unknown | No limit |

The app looks the class up for you on [lightpollutionmap.info](https://www.lightpollutionmap.info) and marks it "automatic". Your current location is looked up again when you have moved about 10 km.

If you know your site better, set it yourself: in **Manage places…**, touch and hold the place (Control-click on Mac), then choose **Light pollution**. The app never replaces a class you set. You can't set one for your current location, so save the spot as a place first.

If you choose **Not set** while automatic lookup is on, the app looks the class up again. To leave it unset, turn off **Set Bortle class automatically** in Settings first.

## Settings

Open Settings with the **gear button** on iPhone and iPad, or Astro Forecast › Settings… (⌘,) on Mac. Changes apply straight away.

### Units and time

These change how things are shown, never the scores.

| Setting | Choices | Notes |
| --- | --- | --- |
| Temperature | **Automatic (region)**, °C, °F | |
| Speed | **Automatic (region)**, km/h, m/s, mph, knots | Used for wind and the jet stream |
| Coordinates | **Decimal**; degrees, minutes, seconds | You can type either format whichever you pick |
| Time display | **Local**, UTC | Local is the time at the place, not where you are |
| Clock | **System setting**, 12-hour, 24-hour | |

Defaults are in bold.

### Weather model

Choose where the weather forecast comes from: **Best match** (the default), ECMWF, GFS (NOAA), ICON (DWD), UK Met Office, Météo-France or GEM (Canada).

Best match uses the most suitable model for each place, and is right for most people. Try another if you know that it does well in your area, or to get a second opinion on a doubtful night. Where a model has no data, Best match fills the gaps.

### Ignore the Moon for deep sky

Off by default. When on, moonlight no longer lowers the deep-sky score. Use it for narrowband imaging, or if trees or buildings hide the Moon. The Moon rows stay visible, and the planetary score doesn't change.

### Set Bortle class automatically

On by default. The app looks up the [light pollution](#light-pollution-bortle-class) at each place that has no class yet. Turning it off stops new lookups and keeps the classes you already have. If you don't see this setting, update the app.

### Observing

These tell the app when you actually observe, so that a night is not called good for hours when you are asleep. They affect both scores.

<img src="screenshots/iphone/iphone-settings.png" width="280" alt="Settings, scrolled to the weather model, the Moon and the Observing section, with one observation window from 20:00 to 01:00 and 3 consecutive hours">

**Observation windows** (default: all night). Add up to two, such as 19:00 to 24:00 and 04:00 to 06:00. Only hours inside a window count towards the score, and the better window sets it.

- Hours are in the place's own time, even when the app shows UTC.
- A window can run past midnight: 22:00 to 02:00 works.

**Ignore twilight** (default: off). Leaves out hours before full dark. For deep sky, that is until the Sun is 18° below the horizon. For planets it is only 6°, because they show up well in a brighter sky.

**Consecutive hours** (default: 1, up to 8). Set this to how long you need to make a session worthwhile. At 2 or more, a night is scored by the *average* of its best unbroken run of that length. For example, at 3, one excellent hour among bad ones no longer makes a good night. A window shorter than this number is skipped. If no window is long enough, the night scores Bad with the reason "No observing window".

### Evening alert

iPhone and iPad only, and off by default. It sends a notification when tonight looks good enough. The first time you turn it on, allow notifications when asked.

| Option | What it does | Default |
| --- | --- | --- |
| Place | Which place to check | Current location |
| Score | Planetary, Deep sky or Either | Either |
| At least | The lowest rating worth an alert | Good |
| Time | When you want the alert | 16:00 |
| Best night this week | Also tells you when a later night this week beats tonight and meets your rating. Low-confidence nights are left out | Off |

An alert needs a good spell of at least two hours. For **Current location**, it uses the last location the app saw, so open the app when you travel. iOS decides when apps may check in the background, so an alert can arrive earlier or later than the time you set.

### Reset Settings

Puts every setting back to its default, which also turns the evening alert off. Your places and observing log are kept.

## Widgets and Apple Watch

**Widgets** show tonight's scores. Add them in the usual way for your device and look for Astro Forecast:

- iPhone and iPad: small and medium on the Home Screen, and three styles on the Lock Screen.
- Mac: small and medium, on the desktop or in Notification Center.

Edit a widget to choose its **Place**: Same as app, Current location or a saved place. **Score** (iPhone and iPad) chooses what the round Lock Screen widget shows; Both shows the better of the two. Tap a widget to open that night in the app.

**Apple Watch** (watchOS 10 or later) shows tonight, the next nights, what's up and the hours of each night, and adds complications to your watch face. Places and settings come from your iPhone, so change them there. The watch then downloads the forecast itself.

## Observing log and sharing

The **book button** opens your observing log. Tap **+** to record the date, place, how good the seeing and transparency really were, your targets and any notes. The app stores its forecast next to your ratings and, over time, shows how well the two agree and whether the forecast runs high or low at your sites.

The log syncs through iCloud between your iPhone, iPad and Mac. Places and settings don't sync between them.

The **share button** sends a picture of a night's forecast with a text summary. On iPhone, the button on the main screen shares tonight. Open another night to share that one.

## Windows and Android

The forecasts, scores and settings work the same way. The main differences:

- **Managing places.** On Windows, each place has buttons to rename it, set light pollution, move it up or down, and delete it. On Android, the same actions are in each place's menu.
- **Evening alert.** Both have one. On Windows, the PC must be on and you must be signed in.
- **Widgets.** Android has Home Screen widgets. Windows has none.
- **Observing log.** It stays on the device, without iCloud.

See the [README](README.md) for how to get and install them.

## Troubleshooting

**The sky is clear, but the score is low.**
Look at the reason beside the score. Deep sky is often held back by the Moon, twilight or your Bortle class, and planetary by the jet stream. If you set observation windows or consecutive hours, check that they still suit you.

**Deep sky never gets above Fair or Poor.**
Your place's Bortle class is probably limiting it. At class 5 or 6 the best possible score is Fair, and at 7 to 9 it is Poor. Check the class in **Manage places…** and [set it yourself](#light-pollution-bortle-class) if it looks wrong.

**It says "No observing window".**
None of your observation windows has enough dark hours in a row. Lower **Consecutive hours**, or widen a window.

**It says "Offline — showing forecast from…"**
The app couldn't reach the forecast service and is showing the last forecast it saved. Check your connection and refresh.

**It says "The sky brightness for this place couldn't be downloaded".**
The light pollution lookup failed. The app tries again the next time you open it, or you can set the class yourself. Until then, a place with no class has no light pollution limit, so its deep-sky score may be too high.

**My current location is missing or wrong.**
Check that location access is on for Astro Forecast in your device's privacy settings, then press the arrow button. The app only needs your position to about 1 km.

**The evening alert didn't arrive.**
Check that:

- notifications and Background App Refresh are on for Astro Forecast in the Settings app;
- tonight reached your chosen rating for at least two hours;
- the alert is set for the right place.

iOS may also delay or skip background checks, for example in Low Power Mode.

**A widget says "Can't update", or the watch says "Open Astro Forecast on your iPhone".**
Open the app on your iPhone, iPad or Mac and let the forecast load. For the watch, open it on your iPhone with the watch nearby.

**The times look wrong.**
Times are local to the *place*, not to you. For a place in another time zone, a note under the forecast says so. Check too that **Time display** isn't set to UTC.

**Another app gives a different forecast.**
Weather models often disagree, especially about cloud, and every app scores nights in its own way. Try another [weather model](#weather-model) to see how settled the forecast is.

**Still stuck?**
[Open an issue](https://github.com/dewmercer/AstroForecast/issues) with your device, its system version, the app version (Settings › About, or Astro Forecast › About on Mac) and what you expected to see. A screenshot helps, but hide the place name if you'd rather not share it.

## Privacy and data sources

There are no accounts, ads or tracking. To fetch a forecast, the app sends coordinates rounded to about 1 km or coarser, never your exact position. See the [privacy policy](PRIVACY.md).

- Weather data by [Open-Meteo.com](https://open-meteo.com/), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Place search uses [GeoNames](https://www.geonames.org/) data.
- Air quality: contains modified Copernicus Atmosphere Monitoring Service information.
- Light pollution: [lightpollutionmap.info](https://www.lightpollutionmap.info), using the World Atlas of Artificial Night Sky Brightness (Falchi et al. 2016).

Full credits are in the [README](README.md#credits). Astro Forecast is open source under the [MIT License](LICENSE).
