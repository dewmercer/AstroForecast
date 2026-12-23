# Windows checkpoint 3: the installer

Use the latest green **Windows** run's **AstroForecast-Setup-<version>-x64** artifact. GitHub zips artifacts:
unzip it to get `AstroForecast-Setup-<version>-x64.exe`. This is the file to share with friends.

Uninstall any copy you ran from the zip first: it isn't installed, so just delete its folder.

## Install

- [ ] **Clean account.** Sign in to a Windows account that has never run Astro Forecast (or create a standard,
      non-admin local account for the test) and copy the installer there.
- [ ] **SmartScreen.** Double-click the installer: "Windows protected your PC" appears. **More info** →
      **Run anyway** starts it. There is **no** admin (UAC) prompt at any point.
- [ ] The installer speaks your Windows language (English, French, German, Dutch, Brazilian Portuguese or
      Spanish), installs without asking for a folder, and offers to start Astro Forecast at the end.
- [ ] It installed to `%LOCALAPPDATA%\Programs\AstroForecast` (paste that into File Explorer's address bar).
- [ ] **Start menu.** Astro Forecast is in the Start menu with the star icon, and the window and taskbar show the
      same icon.
- [ ] **Settings › Apps › Installed apps** lists Astro Forecast with its version (e.g. 1.0.42).
- [ ] **First run and location.** On first start, Windows may ask whether Astro Forecast can use your location.
      Allow: the current location appears, and nothing asks you for a place. (Deny instead on a second account: "Add
      your own places" explains that places are added by hand; only **Continue** closes it, and Rome, Italy is added.)
- [ ] Settings → **About Astro Forecast** shows the same version, with its build number.

## Uninstall

- [ ] Turn the evening alert on (any time), and confirm the **Astro Forecast Evening Check** task is in Task
      Scheduler.
- [ ] **Keep data.** Uninstall from Settings › Apps. When asked "Also delete your places, settings and saved
      forecasts?", choose **No** (the default). The app folder and the Start menu entry are gone;
      `%LOCALAPPDATA%\AstroForecast` is still there; the scheduled task is gone (refresh Task Scheduler).
- [ ] Reinstall: your places and settings are back.
- [ ] **Remove data.** Uninstall again and choose **Yes**: `%LOCALAPPDATA%\AstroForecast` is gone too.
- [ ] Nothing is left in `%LOCALAPPDATA%\Programs\AstroForecast`, in the Start menu or in Task Scheduler.

## Screenshot for the README

- [ ] With the app in English (UK) regional format and Windows in dark mode, London selected and a night with
      an interesting grid shown, take a window-only screenshot (**Alt+Print Screen**, or Snipping Tool's window
      mode) and send it back. It becomes `docs/images/windows-window.png`.

Send back anything odd, with a screenshot of just the window or dialog.
