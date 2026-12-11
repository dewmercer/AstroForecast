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

## One download for the other places

- After the place on screen loads (and isn't stale), the app warms the cache for the other places (the current
  location and saved places) in the background: `OpenMeteoClient.prefetch` (C# `PrefetchAsync`).
- Places with a fresh cache (under an hour old), or on the same 0.05° grid point as another, are skipped. One place
  left is an ordinary fetch. Otherwise each endpoint (forecast, air quality, model spread) gets one request listing
  up to 10 places; Open-Meteo answers with an array in the same order (checked against the live API on
  2026-12-11), and each element is decoded as a single-place response and cached.
- Best effort: a failed or malformed combined response leaves the caches as they were, and the place fetches
  normally when shown.
- Why: switching places is instant, and widgets for other places find a fresh cache. The widgets, watch,
  complications and evening check still fetch one place at a time.
- Tests: off by default in `ForecastViewModel`/`NightsViewModel` (the app turns it on), so tests that count
  requests are unaffected.

## What's up cached per night

- `SkyCache.shared` (C# `SkyCache.Shared`) keeps each night's `SkyTonight` per place (keyed on the night's start
  and end and the exact coordinate), the 32 most recent. The night detail (Apple, Windows) and the watch use it,
  so redraws and returning to a night don't recompute 7 planets and 50 deep-sky objects at 10-minute steps.
- In memory only; nothing to invalidate, as the sky for a given night and place never changes.
