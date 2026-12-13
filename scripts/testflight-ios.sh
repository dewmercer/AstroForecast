#!/bin/bash
# Archives, signs and uploads the iPhone/iPad app (with its widgets and the Apple Watch app) to App Store Connect, where it appears in TestFlight
# about 15 minutes later. Takes app-store-upload.sh's other options, such as --build N, --testflight-only (internal
# testers only) or --export-only (build and sign without uploading). See docs/app-store.md.
#
# Usage: scripts/testflight-ios.sh [--build N] [--testflight-only] [--export-only] [--allow-dirty]
set -euo pipefail
exec "$(dirname "$0")/app-store-upload.sh" --platform ios "$@"
