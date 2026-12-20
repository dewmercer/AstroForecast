#!/bin/bash
# scripts/app-store-upload.sh
#
# Purpose:
#   Archives, signs and uploads the iPhone/iPad app (with the watch app) and the Mac app to App Store
#   Connect for TestFlight and the App Store.
#
# Copyright (c) 2026 David Mercer
# SPDX-License-Identifier: MIT

# Archives the iPhone/iPad app (with its widgets and the Apple Watch app) and the Mac app (with its widgets), signs
# them for the App Store and uploads them to App Store Connect. Every upload lands in TestFlight; the same build is
# then submitted to the App Store from App Store Connect (see docs/app-store.md).
#
# Usage:
#   scripts/app-store-upload.sh [--platform ios|mac|all] [--build N] [--testflight-only] [--export-only] [--allow-dirty]
#
#   --platform         which app to upload (default: all)
#   --build N          the build number, the same for every target (default: the date and time, yyyymmddHHMM,
#                      so each upload's number is higher than the last)
#   --testflight-only  mark the build for internal TestFlight testers only; it can never be submitted to the store
#   --export-only      build and sign the .ipa/.pkg in build/appstore/ without uploading (a local test run)
#   --allow-dirty      upload even with uncommitted changes to tracked files (normally refused, so a temporary
#                      hook, such as a screenshot one, never reaches testers)
#
# Signing in: by default the upload uses the Apple account signed in to Xcode (Settings › Accounts), so nothing is
# asked here. For an App Store Connect API key instead, set ASC_KEY_PATH (the .p8 file), ASC_KEY_ID and
# ASC_ISSUER_ID. The app must already exist in App Store Connect (bundle id org.davemercer.astroforecast, with its iOS
# and macOS platforms).
set -euo pipefail

# A release must carry the lightpollutionmap.info key, or automatic Bortle lookups would be skipped.
"$(cd "$(dirname "$0")" && pwd)/require-lightpollution-key.sh"

# The Apple developer team that signs the apps.
TEAM_ID=439DFSB44F
# The repository root.
ROOT=$(cd "$(dirname "$0")/.." && pwd)
# Where archives, export options and exports go.
OUT="$ROOT/build/appstore"

# The options, with their defaults: which apps, the build number, internal testers only, upload or export, and
# whether uncommitted changes are allowed.
platform=all
build=$(date +%Y%m%d%H%M)
internal_only=false
destination=upload
allow_dirty=false
while [ $# -gt 0 ]; do
    case "$1" in
        --platform) platform="$2"; shift 2 ;;
        --build) build="$2"; shift 2 ;;
        --testflight-only) internal_only=true; shift ;;
        --export-only) destination=export; shift ;;
        --allow-dirty) allow_dirty=true; shift ;;
        -h|--help) sed -n '11,29p' "$0"; exit 0 ;;
        *) echo "Unknown option: $1 (see --help)" >&2; exit 2 ;;
    esac
done
case "$platform" in
    ios) platforms="iOS" ;;
    mac) platforms="macOS" ;;
    all) platforms="iOS macOS" ;;
    *) echo "--platform must be ios, mac or all" >&2; exit 2 ;;
esac
case "$build" in
    ''|*[!0-9.]*) echo "--build must be a number such as 42 or 1.0.42" >&2; exit 2 ;;
esac

# Signing in to App Store Connect: an API key when one is given, otherwise Xcode's account.
auth=()
if [ -n "${ASC_KEY_PATH:-}" ]; then
    : "${ASC_KEY_ID:?Set ASC_KEY_ID with ASC_KEY_PATH}" "${ASC_ISSUER_ID:?Set ASC_ISSUER_ID with ASC_KEY_PATH}"
    auth=(-authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
fi

# The marketing version, from project.yml.
version=$(sed -n 's/^ *MARKETING_VERSION: *"\{0,1\}\([0-9.]*\)"\{0,1\}.*/\1/p' "$ROOT/project.yml" | head -1)
# Prints a step heading.
step() { printf '\n==> %s\n' "$*"; }

cd "$ROOT"
mkdir -p "$OUT"

# An upload is built from committed code only: uncommitted edits (a temporary launch hook, say) would ship.
if [ "$destination" = upload ] && [ "$allow_dirty" = false ] && ! git diff --quiet HEAD --; then
    echo "Uncommitted changes to tracked files; commit or discard them first (or pass --allow-dirty):" >&2
    git status --short --untracked-files=no >&2
    exit 1
fi

step "Generating the Xcode project and checking the Mac Info.plist"
xcodegen generate --quiet
python3 scripts/check-mac-infoplist.py

cat > "$OUT/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>app-store-connect</string>
    <key>destination</key><string>$destination</string>
    <key>teamID</key><string>$TEAM_ID</string>
    <key>signingStyle</key><string>automatic</string>
    <key>uploadSymbols</key><true/>
    <key>manageAppVersionAndBuildNumber</key><false/>
    <key>testFlightInternalTestingOnly</key><$internal_only/>
</dict>
</plist>
EOF

for p in $platforms; do
    archive="$OUT/AstroForecast-$p-$version-$build.xcarchive"
    step "Archiving the $p app: version $version, build $build"
    rm -rf "$archive"
    xcodebuild archive -quiet \
        -project AstroForecast.xcodeproj -scheme AstroForecast \
        -destination "generic/platform=$p" \
        -archivePath "$archive" \
        CURRENT_PROJECT_VERSION="$build" \
        -allowProvisioningUpdates ${auth[@]+"${auth[@]}"}

    if [ "$destination" = upload ]; then
        step "Uploading the $p build to App Store Connect"
    else
        step "Exporting the $p build to $OUT/export-$p (not uploaded)"
    fi
    rm -rf "$OUT/export-$p"
    xcodebuild -exportArchive -quiet \
        -archivePath "$archive" \
        -exportOptionsPlist "$OUT/ExportOptions.plist" \
        -exportPath "$OUT/export-$p" \
        -allowProvisioningUpdates ${auth[@]+"${auth[@]}"}
done

step "Done"
if [ "$destination" = upload ]; then
    echo "Version $version ($build) is processing in App Store Connect; it appears in TestFlight in about 15 minutes."
    [ "$internal_only" = true ] && echo "It's for internal TestFlight testers only."
else
    find "$OUT" -maxdepth 2 \( -name '*.ipa' -o -name '*.pkg' \) -exec ls -lh {} \;
fi
