# What's up tonight

Decided by Claude while Dave was away (2026-12-10); feature 4 of the list Dave picked.

**Intent.** Say what is worth looking at on a night, next to whether the sky will be good: planets, meteor
showers and lunar eclipses.

**Design.**
- Kit (`Sky/`), Foundation only:
  - `Planets`: JPL's Keplerian elements with rates (Standish, valid 1800–2050), geocentric, with precession to
    the equinox of date. Tested against JPL Horizons at two dates per planet: within 0.1°.
  - `LunarEclipses`: partial and total eclipses, found numerically from the Moon's distance to the umbra's centre
    (the Kit's Meeus Moon and Sun; umbra × 1.02 as NASA's tables). Tested against NASA's 2025–2028 list: greatest
    eclipse within 3 minutes. Penumbral eclipses are left out as too faint to notice.
  - `MeteorShowers`: the ten major IMO showers with typical active dates, peak, ZHR and radiant declination.
    Peak dates are fixed (they drift by a day or so between years).
  - `SkyTonight.compute(window:coordinate:)`: planets at least 10° up during the dark interval (or while the Sun
    is down on nights without one), with when they are up and how high they get, sorted by when they are highest;
    showers active that evening whose radiant climbs at least 20° at the place; an eclipse whose partial phase
    falls in the night's window while the Moon is above the place's horizon.
- App: a "What's up" section under the hourly grid on each night's detail screen (iPhone, iPad, Mac), computed
  on the fly (milliseconds). Not on the widgets or watch, which have no room for it. Windows follows in the
  Windows batch.
- Solar eclipses, comets, conjunctions and the ISS were left out: each needs much more (local circumstances,
  live orbital elements) for a rarely shown line.

## Apple Watch (2026-12-11)

The watch app gets a "What's up" page after the nights (the last vertical page): the same lines as the phone, from
the same `SkyText`, for the place and night the watch shows. Tonight's sky is computed once per forecast load
(`WatchForecast.sky`), not on every redraw. The complications are unchanged.

## Deep-sky objects (2026-12-11)

What's up also lists deep-sky objects from a curated set of 50 bright Messier objects (`DeepSkyCatalog`, J2000
positions; the C# list is generated from the Swift one). My calls:

- An object counts when it reaches 30° within the dark span (planets need 10°): faint, extended objects drown
  lower down. Nights that never get nautically dark list none.
- At most the 10 brightest by magnitude, then shown in the order they are highest. Line: "M31 · galaxy · highest
  80° at 19:40", with the kind translated; the catalogue number is not, and common names are left out to keep
  the strings few.
- Listed after the showers, on the phone, iPad, Mac and Windows. Not on the watch, to keep its page short.
- Not done: the Moon's glow or the Bortle class hiding faint objects; choosing objects by the user's equipment.
