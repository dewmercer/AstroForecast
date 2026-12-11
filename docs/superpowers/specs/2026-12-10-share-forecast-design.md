# Share a night's forecast

Decided by Claude while Dave was away (2026-12-10); feature 7 of the list Dave picked.

**Intent.** Send a night's forecast to observing friends, which also spreads the app.

**Design.**
- A share button (the system share sheet) shares the night on screen: tonight from the iPhone's list, the selected
  night in the iPad and Mac split view, and the pushed night on iPhone (its own toolbar).
- What is shared: a PNG of the night's card (the same card as tonight's on the main screen), headed by the place
  and signed "Astro Forecast · Weather data by Open-Meteo.com" (the CC BY credit travels with the data). It is
  rendered at 360 pt × 3, in dark colours on a night-sky background, whatever the device's appearance. A text summary
  goes with it for apps that take only text: the night and place, a line per score (rating with best window, or the
  reason when there is none), and the credit.
- Rendering happens only when the user shares (a `Transferable` with a lazy PNG representation).
- Not on the watch, where sharing isn't useful. Windows follows in the Windows batch.
