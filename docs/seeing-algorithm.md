# Seeing algorithm (v1)

Seeing is the steadiness of the atmosphere, which sets how sharp a telescope image can be. v1 is a heuristic over one Open-Meteo forecast hour, not a physical turbulence model. Implementation: `AstroForecastKit/Sources/AstroForecastKit/Seeing/SeeingModel.swift`. `SeeingModel.version == 1`.

## Inputs

From one `WeatherHour` (and optionally the previous hour):

- Wind speed, direction, temperature and geopotential height at 850, 700, 500, 300, 250 and 200 hPa (1000 and 925 hPa are not used).
- 10 m wind gusts.
- Surface temperature, compared with the previous hour's.

## Formula

```
jet      = max wind speed over 300/250/200 hPa present (nil if none)
shear_i  = |vector dV| between adjacent present levels from 850 up to 200 / dheight_km
lapse_i  = -dT / dheight_km (K/km) for the same pair
weighted = shear_i * (lapse_i < 4 ? 1.25 : 1.0)
maxShear = max weighted
penalty  = clamp((jet - 20)/15, 0, 2.5)
         + clamp((maxShear - 3)/4, 0, 1.5)
         + clamp((windGusts10m - 5)/5, 0, 1.0)
         + (previous != nil && previous.temperature - temperature > 2 ? 0.5 : 0)
rating   = Rating(clamping: 5 - penalty)     // rounds half up, 1...5
```

"Vector dV" is the magnitude of the difference of the (u, v) wind vectors built from speed and direction. Shear is in m/s per km. If no level above 850 hPa is present, the jet and shear terms are skipped and the rating is capped at Fair.

Rating to expected seeing disc:

| Rating | Arcseconds |
|---|---|
| Excellent | 0.5 - 1.0 |
| Good | 1.0 - 1.5 |
| Fair | 1.5 - 2.5 |
| Poor | 2.5 - 4.0 |
| Bad | 4.0 - 6.0 |

## Rationale

- Jet stream: strong winds near the tropopause are the best single predictor of poor seeing, because the high-altitude shear layer drives optical turbulence. Below 20 m/s the effect is ignored; it saturates at 2.5 points.
- Vector wind shear: turbulence forms where wind changes quickly with height. Using the vector difference captures direction changes as well as speed changes.
- Stable layers: in a stable layer (lapse rate under 4 K/km) shear is not damped by convection and turns into turbulence, so it is weighted 1.25x.
- Surface gusts: ground-level turbulence and mixing degrade the lowest layer, which matters for the observer's own site.
- Rapid cooling: a surface temperature drop of more than 2 K in an hour suggests an unsettled boundary layer and tube/ground currents.

## Coefficients

All thresholds and weights above are starting values chosen from general experience, not fitted to data. Spot checks (below) should drive tuning; bump `version` when coefficients change.

## Known limitations

- Resolution is coarse: the model has only six pressure levels, so thin shear layers are missed.
- No terrain, urban heat island, dome or tube effects, which often dominate at the telescope.
- Wind from the nearest model grid cell may not match the site.
- No boundary-layer height or humidity term.
- Arcsecond ranges are indicative bands per rating, not measurements.

## Spot checks (v1)

Night of 2026-12-10, fetched about 10:35 UTC that day. "Ours" is `SeeingModel` v1 on the Open-Meteo forecast for the hour. 7Timer! is `astro.php` (init 2026121006), mapped from its 1–8 scale to our 1–5 by arcseconds: 1–3 (under 1″) → 5, 4–5 (1–1.5″) → 4, 6–7 (1.5–2.5″) → 3, 8 (over 2.5″) → 2. 7Timer! has no class for our Bad. Meteoblue is its astronomy seeing page: seeing index 1 / index 2 (each 1–5, 5 best) and its arcsecond estimate. Times are local, at 7Timer!'s 3-hour steps.

| Location | Local time | Ours | 7Timer! (raw → mapped) | Meteoblue (index 1 / 2, arcsec) |
|---|---|---|---|---|
| London 51.51, −0.13 (GMT) | 18:00 | 2 | 6 → 3 | 2 / 1, 1.96″ |
| | 21:00 | 1 | 6 → 3 | 1 / 1, 2.18″ |
| | 00:00 | 1 | 5 → 4 | 3 / 1, 1.91″ |
| | 03:00 | 1 | 6 → 3 | 3 / 1, 1.93″ |
| | 06:00 | 2 | 6 → 3 | 1 / 1, 1.84″ |
| Denver 39.74, −104.99 (MST) | 17:00 | 4 | 5 → 4 | 5 / 5, 0.70″ |
| | 20:00 | 4 | 5 → 4 | 5 / 5, 0.65″ |
| | 23:00 | 3 | 5 → 4 | 5 / 5, 0.59″ |
| | 02:00 | 4 | 5 → 4 | 5 / 5, 0.47″ |
| | 05:00 | 3 | 5 → 4 | 5 / 5, 0.40″ |
| Sydney −33.87, 151.21 (AEDT) | 20:00 | 3 | 4 → 4 | 4 / 3, 2.13″ |
| | 23:00 | 4 | 6 → 3 | 4 / 3, 1.80″ |
| | 02:00 | 4 | 5 → 4 | 4 / 2, 1.53″ |
| | 05:00 | 4 | 5 → 4 | 4 / 3, 1.42″ |

Agreement: all three sources rank London (jet stream 50–60 m/s) worst and Denver best or joint best, so v1 is not inverted and the coefficients are unchanged. Ours reads about one step more pessimistic than both under a strong jet (London) and 1–2 steps below Meteoblue at Denver.
