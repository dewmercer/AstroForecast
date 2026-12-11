# Parity fixtures

The Windows engine (`windows/AstroForecast.Core`) must give the same results as the Swift Kit. These files pin that:

- `cases.json`: each case's place, `placeID`, options, and `now` (Unix seconds). A case without `now` takes it from `inputs/<id>-meta.json`, written when its inputs were recorded. `inputs` reuses another case's input files.
- `inputs/<id>-forecast.json`, `<id>-air.json`: raw Open-Meteo responses, from the Kit's exact request URLs.
- `expected/<id>.json`: what the Swift Kit builds from them (nights, hours with intermediates, tonight, and notification decisions for each score kind × Poor/Good/Excellent). Times are Unix seconds. Limiting factors are strings: `cloud:80`, `haze:1.2`, `jetStream:41`, `gusts:12`, `moon:78`, `seeing`, `cooling`, `transparency`, `twilight`, `none`.

Regenerate after any Kit scoring change (and port the change to C# in the same commit):

    swift run --package-path AstroForecastKit ParityExport export windows/Parity

Record fresh inputs (dev only; changes the expected outputs): `scripts/record-parity-inputs.sh`.
