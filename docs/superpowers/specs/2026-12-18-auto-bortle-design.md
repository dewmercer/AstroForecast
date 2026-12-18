# Automatic Bortle class

Requested by Dave, 2026-12-18, for 1.2.0.

**Intent.** Light pollution caps the deep-sky score (see `2026-12-10-light-pollution-design.md`), but today the user has
to know a place's Bortle class and enter it. Most people don't. Look it up for them from lightpollutionmap.info, so
the deep-sky score is honest about sky glow with no effort, including for the current location, which today never has a
class because it moves.

**Goals.**
- A setting, "Set Bortle class automatically", default On, on iPhone, iPad, Mac, Windows and Android.
- On: a new place with no class gets one from lightpollutionmap.info; the current location keeps one that follows it.
- Off: the app behaves exactly as it does today.
- A failed lookup shows a message and leaves that place as it is today (no class, deep sky uncapped).
- lightpollutionmap.info is credited in the About screen and everywhere else the data sources are credited.

**Non-goals.**
- Never overwrite a class the user set by hand.
- No change to the cap table or scoring.
- No offline light-pollution atlas bundled in the app.
- No new Apple Watch or widget behaviour: they already receive `Place.bortle` with the places.

**Anti-goals.** A failed or missing lookup must never block the forecast, change a score for the worse than today, or
nag on every refresh. The key must never be committed, printed or logged.

**Constraints.**
- The key is not in the repo. The owner of lightpollutionmap.info has agreed to the key shipping in the app; extraction
  from a published binary is accepted. See Key handling.
- The Kit imports Foundation only. The lookup, the brightness-to-class conversion and the move rule live in the Kit and
  are ported to `windows/AstroForecast.Core` and `android/core` in the same commit, with parity cases.
- Privacy: coordinates rounded to 2 places (about 1 km), as for Open-Meteo, are sent to a second service.
  `PRIVACY.md`, the README privacy section and the App Store privacy answers (`docs/app-store.md`) are updated.
- Localisation: every new string in all five languages (`check-localizations.py`); platform strings follow the usual
  catalogs.

**Approaches considered.**
1. Look up on the device, key in the build (chosen). Simple, works offline from the cache afterwards, no server of
   ours. Costs: the key can be extracted from a binary, accepted by Dave and the site owner.
2. A small proxy on Dave's server holding the key. Hides the key, but adds a server, a cost and an outage mode to an
   app that today has none, and breaks the "no server of ours" privacy statement. Rejected.
3. Bundle a coarse Bortle atlas. No network, no key, but large, stale and still needs a data licence. Rejected.

**Design.**

*Setting.* `autoBortle`, default true, stored with the other settings (App Group on Apple, so widgets and the watch can
ignore it; they only read `Place.bortle`). Settings gets a switch and a footer: "Looks up each place's sky brightness on
lightpollutionmap.info. Classes you set yourself are never changed."

*Lookup.* Confirmed on 2026-12-18 with the real key. `GET https://www.lightpollutionmap.info/QueryRaster/?ql=wa_2015&qt=point&qd=<lon>,<lat>&key=<key>`
answers HTTP 200 with a bare number as plain text: the World Atlas 2015 artificial sky brightness in mcd/m² (London
51.51, -0.13 gave 11.339; Kielder 55.23, -2.58 gave 0.0191; mid-ocean gave 0). Longitude comes first in `qd`. A missing or
wrong key answers "Invalid or missing authentication" (not a number, so it is a decoding failure). The Kit conversion adds the
natural background of 0.174 mcd/m², converts to magnitudes per square arcsecond, `sqm = -2.5 * log10((artificial +
0.174) / 1000 / 1.08e5)` (London 17.43, Kielder 21.87, so London is 9 and Kielder 3), and maps that to a class with the usual Bortle SQM bands:
>= 21.97 gives 1 (21.99 is the usual edge, but the natural sky alone computes to 21.98 with these constants); >= 21.89 gives 2; >= 21.69 gives 3; >= 20.49 gives 4; >= 19.50 gives 5; >= 18.94 gives 6; >= 18.38 gives
7; >= 17.80 gives 8; below that 9. These bands are my call (the cap table is coarse, and the boundaries that matter are
3|4, 4|5 and 6|7). Results are cached by place, so a place is looked up once.

*New places.* When a place is saved without a class and the setting is on, the lookup runs in the background and
fills `Place.bortle`. A class the user sets is marked as theirs and never replaced. The Places screen shows "Bortle 5"
as today; an automatic class is labelled so the user can tell it from their own, and choosing a class by hand replaces
it.

*Current location.* The current place stores its class with the coordinate it was pulled at. At each refresh (where the
fix is already read and rounded) the app looks up again when there is no class yet, when the place is 10 km or more from
that coordinate, or when the setting has just been turned on. 10 km, not 50: Bortle can fall from 8 to 4 within 20 to
30 km of a city. The distance is a Kit constant and is the builder's to tune. Because it runs at refresh time, it adds no
location use and no background work.

*Failure.* No network, an error, a timeout, an unreadable answer or a missing key counts as a failed lookup.
- The place keeps no class, which is today's behaviour. A class that was pulled for a spot the user has since left
  (current location beyond 10 km) is cleared rather than kept wrong.
- A message says the sky brightness could not be downloaded and the deep-sky score is not adjusted for light pollution.
  It appears once per failure and not on every refresh. The next refresh retries.
- A missing key (debug builds, forks, CI tests) is silent: the lookup is skipped, with no banner.

*Setting turned Off.* No lookups. Automatic classes already stored are kept until the user changes them or deletes the
place, so switching Off never changes a score by itself. Clearing them on Off is the alternative; kept is the call.

*Attribution.* Add lightpollutionmap.info (with a link, and the VIIRS-based data it states it uses, worded as the site
asks) wherever Open-Meteo and the other sources are credited: the About screen's Data sources on Apple
(`AboutView.swift`), the Windows settings page, the Android About screen and `Credits.kt`, the README Credits and
Privacy sections, `PRIVACY.md`, and the App Store listing text in `docs/app-store.md`.

**Key handling.**
- One git-ignored local file on Dave's Mac holds the key, like `android/keystore.properties`. It is never printed.
- Release builds (`make-dmg.sh`, `app-store-upload.sh`, the TestFlight scripts, `./gradlew :app:releaseApk`) read it and
  put the key into the build; they stop with a clear error if it is missing.
- Windows releases are built in CI, so the key is a GitHub Actions secret, handled like the signing certificate.
- Debug builds, forks and CI test runs without the key work, with lookups skipped.
- A test fails if a release configuration would ship without the key, and `check-repo.py` is told to treat the key file
  as secret.

**Left to the builder.** The endpoint and response shape; the brightness thresholds; the cache location and expiry;
where the "automatic" label sits in each platform's UI; the wording of the message in five languages; the 10 km
constant; the parity cases (one lookup answer per Bortle band, the 10 km boundary, and failure).

**Testing.** Kit tests with a stubbed client for each band, a failure, a timeout, a missing key, the move rule at just
under and just over 10 km, a hand-set class not overwritten, and the setting Off. The same cases in the C# and Kotlin
suites through the parity fixtures. Hand checks: a real lookup from London, a failure with the network off, and the
message appearing once.
