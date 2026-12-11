# Confidence from model agreement

Cloud is the forecast's biggest source of error, and when independent weather models disagree about it the
forecast deserves less trust. Asked for on 2026-12-11; the choices below are my calls.

- **Which models:** ECMWF IFS, GFS and ICON, three independent global models available everywhere. They are compared
  whatever model the user chose in Settings, so the check means the same thing for every place and setting.
- **Request:** a separate, small request (`hourly=cloud_cover&models=ecmwf_ifs025,gfs_seamless,icon_seamless`), not
  extra columns on the main forecast, which would triple its pressure-level payload. It runs alongside the forecast
  and air-quality requests; if it fails, the forecast is scored as before. Its result is cached in the forecast
  bundle (`cloudSpread`, absent in older cache files).
- **Measure:** each hour's spread is the highest model's total cloud cover minus the lowest's (hours with at least
  two models). A night's spread is the mean over its dark hours.
- **Rule:** a mean spread of 40 points or more (`ModelSpread.disagreement`) makes both of the night's scores low
  confidence (faded), on any night, including tonight. The lead-time rule (nights 4–7, seeing after night 2) still
  applies.
- **UI:** the row caption reads "Models disagree" instead of "Low confidence"; the night detail says "The weather
  models disagree on cloud: N points apart on average." Windows matches (`AstroForecast.Core` and view models).
- **Not done:** the watch and widgets fade the scores (through the confidence) but don't explain why.
