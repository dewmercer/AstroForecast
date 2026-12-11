# Weather model setting

Decided by Claude while Dave was away (2026-12-10); Dave asked for a setting to choose the Open-Meteo model.

**Intent.** Let the user pick which Open-Meteo weather model the forecast comes from, instead of always "best match".

**Design.**
- Models offered: Best match (default), ECMWF IFS 0.25°, GFS, ICON, UK Met Office, Météo-France, GEM. Chosen after a
  live probe (London, 8 days) of every variable the scores use. JMA and ECMWF AIFS were left out: they lack gusts,
  visibility and upper-air humidity.
- Gaps: no model is complete (ECMWF, ICON and GEM have no visibility). A non-default model is requested together with
  best match in one call (`models=<model>,best_match`). Per variable and hour, the chosen model's value is used and
  best match fills its nulls. So every model can be scored, and the number of requests stays the same.
- Cache: one file per place and model. Best match keeps the existing file name, so existing caches stay valid.
- Reach: the app (iPhone, iPad, Mac), the evening alert, the widgets (App Group setting), the watch app and its
  complications (`WatchSnapshot.weatherModelKey`), and Windows (setting, nights, evening check). A change refetches the
  place on screen and re-runs tonight's alert check, as an alert-rule edit does.
- UI: Settings › Weather model, with a footer explaining best match and the gap filling. Only "Best match" is
  translated; the model names are proper nouns.

**Approaches considered.** A second request for best match only when gaps appear (more requests, more code), or
offering only the complete models (drops ECMWF and ICON, the ones astronomers ask for most). One combined request was
chosen.
