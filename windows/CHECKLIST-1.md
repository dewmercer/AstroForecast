# Windows checkpoint 1: the app shell

Thank you for testing on your PC. This checks the window, the nights list and the night detail.

## Get the build

1. Open the repository on GitHub, then **Actions** → **Windows** → the latest green run for the `windows-app` branch.
2. Under **Artifacts**, download **AstroForecast-win-x64**. GitHub zips the artifact, so unzip it, then unzip
   `AstroForecast-win-x64.zip` inside it into a folder, for example `Downloads\AstroForecast`.
3. Run `AstroForecast.exe`. Windows SmartScreen may say "Windows protected your PC" because the app is unsigned:
   choose **More info** → **Run anyway**.

## Check

- [ ] **London shows real data.** Add London as a place (the **Add a place** button; until Task 6 lands, the place
      list comes from `%LOCALAPPDATA%\AstroForecast\places.json`). The list shows seven nights, tonight first, with
      both scores, reasons and best windows. Compare one night with the iPhone or Mac app: the ratings, the best
      windows and the reasons should match.
- [ ] **Night detail.** Selecting a later night shows its detail on the right: the title, darkness and Moon lines,
      both scores in full and the hourly grid. Nights 4–7 say "Low confidence" and their grid rows are faded.
- [ ] **Hourly grid scrolling.** Make the window narrow until the grid no longer fits: it scrolls sideways, with the
      row names staying put. Make it wide: the columns stretch to fill the pane (up to a limit).
- [ ] **Light and dark themes.** Switch Windows between light and dark (Settings → Personalisation → Colours →
      Choose your mode). The app follows at once; every rating colour and the grid's shading stay legible in both.
- [ ] **Minimum size.** Drag the window as small as it goes: nothing overlaps or is cut off in a way that hides a
      score, and the title bar buttons (Refresh, Settings, minimise, maximise, close) all still work.
- [ ] **Refresh.** The Refresh button shows a spinner while loading.
- [ ] **Offline.** Turn off Wi-Fi and press Refresh after an hour or more: an orange banner says the forecast is from
      earlier. With no saved forecast for a place, the window says it couldn't load the forecast and offers **Retry**.

Note anything odd (a screenshot of just the app window helps) and send it back.
