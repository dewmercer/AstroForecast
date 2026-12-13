#!/bin/bash
# scripts/record-parity-inputs.sh
#
# Purpose:
#   Records live Open-Meteo responses as inputs for the parity cases that have no fixed time (dev
#   only).
#
# Copyright (c) 2026 David Mercer
# SPDX-License-Identifier: MIT

# Records Open-Meteo inputs for the Windows parity cases that have no fixed "now" in cases.json.
# Dev only (never run in CI). Uses the Kit's exact request URLs, then writes <id>-meta.json with the
# recording time. Afterwards regenerate the expected outputs:
#   swift run --package-path AstroForecastKit ParityExport export windows/Parity
set -euo pipefail
cd "$(dirname "$0")/.."
# The parity fixtures folder.
dir=windows/Parity
swift run -q --package-path AstroForecastKit ParityExport urls "$dir" | while read -r id forecast air; do
    now=$(date +%s)
    curl -fsS "$forecast" -o "$dir/inputs/$id-forecast.json"
    curl -fsS "$air" -o "$dir/inputs/$id-air.json"
    printf '{"now": %s}\n' "$now" > "$dir/inputs/$id-meta.json"
    echo "recorded $id"
done
