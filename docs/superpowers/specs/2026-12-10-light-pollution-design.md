# Light pollution per place

Decided by Claude while Dave was away (2026-12-10); feature 6 of the list Dave picked. Dave chose "you enter the
Bortle class".

Superseded in part: since 1.2.0 the class can also be looked up automatically; see
`2026-12-18-auto-bortle-design.md`.

**Intent.** A clear, moonless night in a city is not an Excellent deep-sky night. Let each place carry its sky glow.

**Design.**
- `Place.bortle` (1–9, optional; nil means unknown and changes nothing). Saved with the places, so it reaches the
  widgets and the watch with them.
- Scoring: a deep-sky cap, `Scoring.lightPollutionCap`: Excellent to class 3, Good at 4, Fair at 5–6, Poor from 7.
  The limiting factor is "Light pollution (Bortle 7)", named after the Moon and twilight on a tie, since those
  change from night to night and the sky glow doesn't. Planetary is unaffected. Ignoring the Moon doesn't lift it.
  The cap is deliberately coarse: Bortle classes are themselves estimates.
- Windows: the engine is ported in the same commit, with a Bortle 7 parity case (`london-bortle7`). Its place
  editor follows in the Windows batch.
- UI (iPhone, iPad, Mac): Places › touch and hold (Control-click on the Mac) › Light pollution › Not set or 1–9,
  each named ("5 · Suburban sky"). The row shows "Bortle 5". The footer links to lightpollutionmap.info, where
  the class can be looked up. The current location has no class: it moves.
- Changing the shown place's class rebuilds its nights without a fetch.
