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

- [ ] The app asks for location once. **Allow**: a progress ring, then "Current location" with seven nights. No
      screen asks for a place.
- [ ] Reinstall and **Don't allow**: "Add your own places" explains that places are added by hand. **Continue** adds
      Rome, Italy and shows its seven nights. The next launch neither asks nor explains again.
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

## Observing and reset

- [ ] **Settings › Observing** shows "Observation windows: All night", **Add observation window**, **Ignore
      twilight** (off) and **Consecutive hours** (1), with the explanation underneath.
- [ ] **Add observation window** adds **Window 1** at 19:00 – 00:00, then **Window 2** at 04:00 – 06:00, and the
      row goes away. The hour menus follow the Clock setting. The bin removes a window.
- [ ] Change a window and go back: the nights are re-rated straight away. **Consecutive hours** 3 with only a
      04:00 – 06:00 window reads **Bad · No observing window**.
- [ ] On a night, a frame runs round the hours the scores came from; with windows set, a bar runs along the top of
      the hours in them and the rest are dimmed. The legend explains both (and twilight, when ignored).
- [ ] **Reset Settings** asks first; **Cancel** changes nothing. Confirming puts every setting back and turns the
      evening alert off. Places, the log and the place on screen are kept.

## Log and share

- [ ] On a night, **Share** sends text and a picture of the scores and grid (try Messages or email).
- [ ] Observing log: add an entry, edit it, delete it; entries survive closing and reopening the app.

## Update

- [ ] Install a newer APK over this one: it installs without uninstalling, and places, settings, log, alert and
      widgets are all still there.
