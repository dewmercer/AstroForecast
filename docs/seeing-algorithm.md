# Seeing algorithm (v2)

Seeing is the steadiness of the atmosphere, which sets how sharp a telescope image can be. The model is a heuristic over one Open-Meteo forecast hour, not a physical turbulence model. Implementation: `AstroForecastKit/Sources/AstroForecastKit/Seeing/SeeingModel.swift`. `SeeingModel.version == 2` (v2 has the same formula as v1 with two thresholds retuned; see [Coefficients](#coefficients)).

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
penalty  = clamp((jet - 25)/15, 0, 2.5)
         + clamp((maxShear - 8.5)/4, 0, 1.5)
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

- Jet stream: strong winds near the tropopause are the best single predictor of poor seeing, because the high-altitude shear layer drives optical turbulence. Below 25 m/s the effect is ignored; it saturates at 2.5 points.
- Vector wind shear: turbulence forms where wind changes quickly with height. Using the vector difference captures direction changes as well as speed changes. Only shear above 8.5 m/s per km counts: across the coarse levels the model has, moderate shear is common on ordinary nights and much of it sits in the same 500-300 hPa layer the jet term already counts.
- Stable layers: in a stable layer (lapse rate under 4 K/km) shear is not damped by convection and turns into turbulence, so it is weighted 1.25x.
- Surface gusts: ground-level turbulence and mixing degrade the lowest layer, which matters for the observer's own site.
- Rapid cooling: a surface temperature drop of more than 2 K in an hour suggests an unsettled boundary layer and tube/ground currents.

## Coefficients

v1 used starting values chosen from general experience: jet onset 20 m/s, shear onset 3 m/s/km, gust onset 5 m/s. Spot checks showed v1 read 1-2 steps more pessimistic than 7Timer! and Meteoblue without inverting any case, so v2 retunes only the two onsets that drive the bias:

| Term | v1 onset | v2 onset | Slope and cap (unchanged) |
|---|---|---|---|
| Jet stream | 20 m/s | 25 m/s | 1 point per 15 m/s, cap 2.5 |
| Lapse-weighted shear | 3 m/s/km | 8.5 m/s/km | 1 point per 4 m/s/km, cap 1.5 |
| Surface gusts | 5 m/s | 5 m/s | 1 point per 5 m/s, cap 1.0 |
| Rapid cooling | > 2 K/h | > 2 K/h | 0.5 |

How they were chosen (see [Spot checks (v2)](#spot-checks-v2)): the locations were split into a fit half and a held-out half before fitting. On the fit half, a grid over the jet, shear and gust onsets picked the smallest change, measured in penalty points shifted, that brought the mean bias against the average of the two references within ±0.05. The answer moves only the jet onset (+5 m/s) and the shear onset (+5.5 m/s/km), about 1.7 penalty points in all. The formula, the slopes, the caps and the 1.25x stable-layer weight are unchanged, and every term stays monotonic. It was then checked once on the held-out half.

Rationale: a 25-35 m/s upper wind is an ordinary mid-latitude winter night, and both references treat it as at most a mild degradation. The old 3 m/s/km shear onset charged a penalty on most nights (the median lapse-weighted shear in the sample was 6.8 m/s/km), largely double-counting the jet. The split between the two onsets is not well determined: fitting the held-out half alone prefers a later jet onset and an earlier shear onset (35 m/s, 5.5 m/s/km) for the same total relief. Re-check both when more spot checks are available, and bump `version` when coefficients change.

## Known limitations

- Resolution is coarse: the model has only six pressure levels, so thin shear layers are missed.
- No terrain, urban heat island, dome or tube effects, which often dominate at the telescope.
- Wind from the nearest model grid cell may not match the site.
- No boundary-layer height or humidity term.
- Arcsecond ranges are indicative bands per rating, not measurements.

## Transparency, smoke and haze

Transparency is how clear the air is, which sets how faint a target you can see. It is a separate heuristic, `TransparencyModel.rating` in `AstroForecastKit/Sources/AstroForecastKit/Seeing/TransparencyModel.swift`:

```
penalty = clamp((meanRH(850/700/500 hPa) - 40)/25, 0, 2)
        + clamp(highCloud/40, 0, 1.5)
        + clamp((aod - 0.1)/0.15, 0, 1.5)     // aerosol optical depth at 550 nm
        + (visibility < 10 km ? 0.5 : 0)
rating  = Rating(clamping: 5 - penalty)
```

The aerosol optical depth (AOD) comes from the Open-Meteo Air Quality API, which serves the Copernicus Atmosphere Monitoring Service (CAMS) forecast, including wildfire smoke and desert dust. The graded term saturates at 1.5 steps from AOD 0.325, so on its own thick smoke could still leave a cloudless night rated Average for deep sky.

### Aerosol caps

Smoke and heavy haze therefore also cap the scores, the way cloud does (`AerosolThresholds` and `Scoring.deepSkyAerosolCap` / `planetaryAerosolCap` in `Scoring.swift`):

| AOD | Deep sky | Planetary |
|---|---|---|
| below 0.5 | graded transparency penalty only | unchanged |
| 0.5 to under 1.0 | at most Poor (2) | unchanged |
| 1.0 and above | Bad (1) | at most Poor (2) |

At AOD 1 only about a third of starlight gets through overhead, and less towards the horizon, so faint galaxies and nebulae are gone. Planets stay visible but dim and reddened; seeing itself is unaffected, so the planetary cap is milder. Below the caps the planetary score still uses transparency + 1 as before. Ignoring the Moon for deep sky does not change the caps.

When a cap sets the score, the limiting factor is "Smoke/haze" with the hour's AOD to one decimal, e.g. "Smoke/haze (AOD 1.2)". Tie-break: the score's terms are listed in order and the first lowest one is named. Deep sky is cloud, then smoke/haze, then darkness (twilight or Moon), then transparency; planetary is cloud, civil twilight, smoke/haze, seeing, then transparency. So when cloud and haze cap at the same level, cloud is named as the more familiar cause, and smoke is named ahead of the general "Haze" (transparency) factor. A night's limiting factor is the most frequent kind across its best window, counting every hour of a kind whatever its value (AOD 0.6, 0.7 and 0.8 are three hours of smoke). The hourly grid has a "Haze (AOD)" row, shaded from AOD 0.5.

### Limitations

- CAMS is coarse (a grid of about 40 km), so local smoke plumes, valley haze and urban pollution are smoothed out.
- New fires are less reliable: CAMS fire emissions come from recent satellite fire observations and are assumed to persist, so a fire that starts or flares after them, or a plume's exact track, may be missed or misplaced.
- AOD is a column total. Smoke high in the atmosphere costs the same as surface haze, though it may not be visible at ground level.
- The Air Quality forecast covers fewer days than the weather forecast; beyond it there is no AOD, so no aerosol penalty or cap, and the row shows "–".

## Spot checks (v2)

Forecasts of 2026-12-10 (fetched about 17:30 UTC; 7Timer! `astro.php` init 2026121012), nights 0-2 at 7Timer!'s 3-hour steps with the Sun below -6°. 12 public city-centre coordinates, 117 samples. Night 2 is mostly its evening because Meteoblue's page ends at local midnight on day 3. Delhi was tried but dropped (its UTC+5:30 hours never line up with 7Timer!'s steps) and replaced by Beijing. Sources: [7Timer! astro](https://www.7timer.info/doc.php?lang=en#astro) and [Meteoblue seeing](https://www.meteoblue.com/en/weather/outdoorsports/seeing), mapped to 1-5 as in the v1 section (Meteoblue by its arcsecond estimate). The reference is the mean of the two mapped values. Bias is ours minus reference; ρ is Spearman rank correlation over samples.

| Half | Samples | Bias v1 → v2 | MAE v1 → v2 | ρ v1 → v2 |
|---|---|---|---|---|
| Fit (London, Denver, Sydney, Madrid, Tokyo, São Paulo) | 62 | −0.79 → −0.05 | 1.31 → 1.10 | 0.37 → 0.33 |
| Held out (Amsterdam, Phoenix, Chicago, Cape Town, Beijing, Auckland) | 55 | −1.33 → −0.24 | 1.44 → 0.93 | 0.23 → 0.20 |
| All | 117 | −1.04 → −0.14 | 1.37 → 1.02 | 0.36 → 0.34 |

For scale, the two references agree with each other at only ρ ≈ 0.5 (7Timer! vs Meteoblue, mapped). Against Meteoblue's own index (mean of index 1 and 2) instead of its arcseconds, v2's overall bias is +0.25, so the residual is within the spread between the references.

Mean per location (1-5):

| Location | Samples | Jet m/s | Shear m/s/km | Gust m/s | 7Timer! | Meteoblue | Ref | v1 | v2 |
|---|---|---|---|---|---|---|---|---|---|
| London 51.51, −0.13 | 13 | 40 | 6.7 | 6.2 | 3.3 | 3.2 | 3.2 | 2.5 | 3.6 |
| Denver 39.74, −104.99 | 10 | 31 | 9.2 | 6.5 | 4.5 | 4.9 | 4.7 | 2.7 | 3.9 |
| Sydney −33.87, 151.21 | 8 | 24 | 5.8 | 3.7 | 4.0 | 4.2 | 4.1 | 4.2 | 5.0 |
| Madrid 40.42, −3.70 | 12 | 13 | 3.9 | 1.9 | 4.0 | 4.0 | 4.0 | 4.8 | 5.0 |
| Tokyo 35.68, 139.69 | 11 | 77 | 12.1 | 5.2 | 4.0 | 2.9 | 3.5 | 1.0 | 1.6 |
| São Paulo −23.55, −46.63 | 8 | 21 | 4.4 | 5.4 | 5.0 | 4.5 | 4.8 | 4.4 | 4.9 |
| Amsterdam 52.37, 4.90 | 12 | 48 | 8.2 | 9.0 | 2.0 | 2.6 | 2.3 | 1.6 | 2.7 |
| Phoenix 33.45, −112.07 | 10 | 31 | 7.6 | 2.6 | 3.6 | 4.4 | 4.0 | 3.2 | 4.3 |
| Chicago 41.88, −87.63 | 13 | 39 | 7.9 | 10.9 | 4.8 | 3.5 | 4.2 | 2.0 | 2.8 |
| Cape Town −33.92, 18.42 | 5 | 35 | 6.4 | 8.8 | 4.8 | 4.2 | 4.5 | 2.8 | 3.8 |
| Beijing 39.90, 116.40 | 8 | 41 | 7.0 | 2.5 | 3.5 | 2.8 | 3.1 | 2.5 | 3.9 |
| Auckland −36.85, 174.76 | 7 | 41 | 7.4 | 10.7 | 3.9 | 3.9 | 3.9 | 1.7 | 3.0 |

What is left: v2 still reads low under a very strong jet (Tokyo, 77 m/s) and with strong surface gusts (Chicago, Auckland), and now reads slightly high on calm nights (Sydney, Madrid), where it says Excellent and the references say Good. Rank agreement did not improve: raising the onsets puts more calm and moderate hours together at 4-5. The gust onset was left alone because the smallest bias fix did not need it.

## Spot checks (v1)

Kept as history: these ratings are from `SeeingModel` v1 (jet onset 20 m/s, shear onset 3 m/s/km).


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

Agreement: all three sources rank London (jet stream 50–60 m/s) worst and Denver best or joint best, so v1 is not inverted and the coefficients were left unchanged at the time. The v2 spot checks above led to the retune. Ours reads about one step more pessimistic than both under a strong jet (London) and 1–2 steps below Meteoblue at Denver.
