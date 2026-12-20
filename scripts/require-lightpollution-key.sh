#!/bin/bash
# scripts/require-lightpollution-key.sh
#
# Purpose:
#   Stops a release build that would ship without the lightpollutionmap.info API key. Prints nothing from the
#   key file.
#
# Copyright (c) 2026 David Mercer
# SPDX-License-Identifier: MIT

# Usage: scripts/require-lightpollution-key.sh
# Exits 0 when AstroForecast/Config/LightPollution.local.xcconfig exists and sets a non-empty
# LIGHTPOLLUTION_API_KEY; otherwise prints how to fix it and exits 1.

set -euo pipefail

# The git-ignored file that holds the key (override with LIGHTPOLLUTION_KEY_FILE, used by the tests).
KEY_FILE="${LIGHTPOLLUTION_KEY_FILE:-$(cd "$(dirname "$0")/.." && pwd)/AstroForecast/Config/LightPollution.local.xcconfig}"

# The key's value, or empty when the file or the setting is missing.
value=""
if [ -f "$KEY_FILE" ]; then
    value=$(sed -n 's/^[[:space:]]*LIGHTPOLLUTION_API_KEY[[:space:]]*=[[:space:]]*//p' "$KEY_FILE" | head -1 | tr -d '[:space:]')
fi
if [ -z "$value" ]; then
    echo "error: no lightpollutionmap.info API key." >&2
    echo "  Create AstroForecast/Config/LightPollution.local.xcconfig (git-ignored) containing the line:" >&2
    echo "    LIGHTPOLLUTION_API_KEY = <your key>" >&2
    echo "  A release without it would skip automatic Bortle lookups." >&2
    exit 1
fi
