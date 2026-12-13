#!/bin/bash
# scripts/testflight-mac.sh
#
# Purpose:
#   Uploads the Mac app to TestFlight, through app-store-upload.sh.
#
# Copyright (c) 2026 David Mercer
# SPDX-License-Identifier: MIT

# Archives, signs and uploads the Mac app (with its widgets) to App Store Connect, where it appears in TestFlight
# about 15 minutes later. Takes app-store-upload.sh's other options, such as --build N, --testflight-only (internal
# testers only) or --export-only (build and sign without uploading). See docs/app-store.md.
#
# Usage: scripts/testflight-mac.sh [--build N] [--testflight-only] [--export-only] [--allow-dirty]
set -euo pipefail
exec "$(dirname "$0")/app-store-upload.sh" --platform mac "$@"
