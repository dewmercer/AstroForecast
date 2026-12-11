# Android hand-test checklist

For a tester with an Android phone (Android 8.0 or later). Tick each item and note the phone model, Android version
and anything odd. Use your real location or London; never post screenshots that show your home.

## Install

- [ ] Download `AstroForecast-<version>.apk` from the release and open it.
- [ ] Android asks to allow your browser or file manager to install unknown apps: allow it, go back, tap **Install**.
- [ ] If Play Protect warns ("Unsafe app blocked" or "Scan app"), **More details › Install anyway** works.
- [ ] The app appears in the app drawer with the Astro Forecast icon. On Android 13+, a themed icon follows the
      wallpaper colours when themed icons are on.

## First run

- [ ] The app asks for location once. **Allow**: "Current location" appears with seven nights.
- [ ] Reinstall and **Don't allow**: "No places yet" with **Add a place** and **Open app settings**; the app isn't
      asked again on the next launch.
- [ ] Add a place by searching (e.g. "Paris") and by coordinates; both show seven nights.

## Forecast

- [ ] Pull down on the list to refresh. With the phone offline, the last forecast shows with a stale-data note.
- [ ] Tap a night: scores, best windows, the hourly grid (scrolls sideways) and What's up. Long-press a seeing
      value for the tooltip.
- [ ] Rotate the phone; on a tablet or unfolded foldable the list and the night sit side by side.
- [ ] Settings › Display size and text set to the largest: nothing is cut off or overlaps.

## Places and settings

- [ ] Places: rename, set Bortle, move up and down, delete then **Undo**.
- [ ] Units, 12/24-hour clock, ignore the Moon and the weather model each change the list straight away.
- [ ] Android 13+: Settings › Language opens the system's per-app language page; French, German, Dutch, Portuguese
      (Brazil) and Spanish all show translated screens.

## Evening alert

- [ ] Turn on the evening alert: Android 13+ asks for notification permission. Refusing leaves it off with a note
      and **Open app settings**.
- [ ] Set the time a few minutes ahead and the threshold to Bad. A notification arrives at about that time (it can
      be a few minutes late), and tapping it opens tonight.
- [ ] The next evening it fires again without opening the app. Restarting the phone in between doesn't stop it.

## Widgets

- [ ] Long-press the app icon › Widgets: add **Tonight** (2×2) and **Next nights** (4×2).
- [ ] Both show the app's place. Long-press a widget › Settings (or reconfigure) to pick a saved place.
- [ ] Changing the app's place updates a "Same as app" widget within a few seconds.
- [ ] Tapping a night in a widget opens that night in the app.
- [ ] After a few hours, the widgets still show the current night (they refresh about every 2 hours).

## Log and share

- [ ] On a night, **Share** sends text and a picture of the scores and grid (try Messages or email).
- [ ] Observing log: add an entry, edit it, delete it; entries survive closing and reopening the app.

## Update

- [ ] Install a newer APK over this one: it installs without uninstalling, and places, settings, log, alert and
      widgets are all still there.
