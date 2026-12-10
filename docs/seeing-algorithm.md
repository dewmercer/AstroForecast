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

## Spot checks

(Empty until Task 15.)
