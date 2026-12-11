# Windows checkpoint 2: every feature, six languages and the evening alert

Use the latest green **Windows** run's **AstroForecast-win-x64** artifact (see `CHECKLIST-1.md` for how to download
and start it). Unzip it over the old folder, or into a new one.

## Places and location

- [ ] **Location allowed.** With Windows location on (Settings → Privacy & security → Location, with "Let desktop
      apps access your location" on), start the app: a ⌖ current-location entry appears first in the place picker,
      and its coordinates in **Manage places…** are rounded to 2 decimals.
- [ ] **Location denied.** Turn "Let desktop apps access your location" off and restart the app: the current
      location disappears, saved places still work, and **Manage places…** says location access is off, with an
      **Open Settings** button that opens the Windows location page.
- [ ] **Add by search.** **Ctrl+N**, type `Paris`: results appear as you type; pick one and the app shows it.
- [ ] **Add by coordinates.** **Ctrl+N**, type `48.86, 2.35` or `51°30'26"N 0°07'39"W`: a **Use coordinates** button
      appears; leave the name blank and the place is named after its coordinates. `95, 200` says out of range.
- [ ] **Manage places.** Rename, move up and down, and delete places. Deleting the place on screen switches to
      another one.

## Settings

- [ ] **Units.** Temperature and speed follow your region on **Automatic (region)**; choosing °F, mph or knots
      changes the night detail at once (the Jet, Gusts and Temp rows).
- [ ] **Time display.** UTC shows "Times are UTC." and shifts the hours.
- [ ] **Clock.** 12-hour and 24-hour change every time in the app (the night list, the detail grid, the alert time
      picker); **Windows setting** follows Windows' own time format.
- [ ] **Coordinates.** Degrees, minutes, seconds changes how **Manage places…** lists them.
- [ ] **Ignore the Moon for deep sky.** On a bright-Moon night, deep sky changes and the reason no longer says Moon.
- [ ] **About.** Settings → **About Astro Forecast** shows how it works, the data sources (the Open-Meteo and
      licence links open in the browser) and the version. **Esc** or the back arrow returns.

## Languages

Start the app from a terminal in its folder with `--lang`:

```
.\AstroForecast.exe --lang fr
.\AstroForecast.exe --lang de
.\AstroForecast.exe --lang nl
.\AstroForecast.exe --lang pt-BR
.\AstroForecast.exe --lang es
.\AstroForecast.exe --lang en-US
```

- [ ] Each shows the nights, the detail grid, Settings, About and the dialogs in that language, with nothing in
      English except place names. Dates, times and decimals use that language's style (for example `48,86` in
      French). Close the app between languages: a second start hands over to the window already open.
- [ ] Note any wording that reads oddly; the Windows-only strings are marked for review.

## Evening alert

- [ ] In Settings → **Evening alert**, turn it on, pick a place, **Either**, **At least: Bad**, and set the time two
      minutes from now. If Windows shows a "Notifications are off" banner, follow its **Open Settings** button first.
- [ ] Open **Task Scheduler** (Start → "Task Scheduler") → **Task Scheduler Library**: an
      **Astro Forecast Evening Check** task runs daily at that time.
- [ ] Close the app. At the set time a notification says **Observing forecast** with a score, rating, best window
      and the place, e.g. "Planetary: Fair 01:00–04:00 · London".
- [ ] Click the notification: the app opens on that place and tonight's night. Click it again with the app open on
      another place: the same window switches to it.
- [ ] **Once per night.** In Task Scheduler, right-click the task → **Run**: no second notification for the same
      night.
- [ ] **Late run.** Turn the PC off (or sleep it) across the alert time and back on later in the evening: the
      notification arrives soon after you sign in, as long as tonight's best window hasn't ended.
- [ ] Turn the alert off: the task disappears from Task Scheduler.

Send back anything odd, with a screenshot of just the app window or the notification.
