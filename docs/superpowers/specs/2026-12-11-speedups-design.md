# Speedups

Asked for on 2026-12-11 ("implement the speedups"); my calls below.

## Coarser cache keys

- Weather requests and the forecast cache use one grid: the nearest 0.05° (about 5 km), `Coordinate.forecastGrid`
  (C# `ForecastGrid`), with -0.0 folded into 0.0. Before, both rounded to 0.01° (about 1 km).
- Why: a current location that drifts a few hundred metres, or two saved places in the same town, now reuse one
  forecast instead of refetching. Both sides of the prime meridian and the equator share a key.
- Request and cache share the grid, so a cached file always holds the forecast for its own key. It also sends a
  less precise location.
- Cost: the forecast is for a point up to about 3.5 km away. Open-Meteo downscales temperature to the terrain
  height of the point asked for, so a site on a steep slope may see slightly different temperature and dew point.
  Astronomy (dark hours, Moon, What's up) still uses the place's exact coordinate.
- Old 0.01° cache files are not migrated: each place refetches once, and the old files stay in the caches
  directory until the system clears it.
