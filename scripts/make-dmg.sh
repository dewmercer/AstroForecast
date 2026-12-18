#!/bin/bash
# scripts/make-dmg.sh
#
# Purpose:
#   Builds the Mac app for direct distribution as a signed, notarized and stapled DMG.
#
# Copyright (c) 2026 David Mercer
# SPDX-License-Identifier: MIT

# Builds the Mac app for direct distribution and packages it as a signed, notarized and stapled DMG:
#   build/dmg/AstroForecast-<version>.dmg
#
# Usage:
#   scripts/make-dmg.sh [--version 1.0.0] [--keychain-profile notary | --apple-id you@example.com] [--skip-notarize]
#
#   --version           the version in the DMG's name (default: MARKETING_VERSION from project.yml)
#   --keychain-profile  the notarytool credentials saved in the keychain (default: $NOTARY_PROFILE, else "notary")
#   --apple-id          notarize with this Apple ID instead, typing the app-specific password when asked
#   --skip-notarize     build and sign the DMG but don't notarize it (a local test run)
#
# Notarizing uses the keychain profile, saved once with:
#   xcrun notarytool store-credentials notary --apple-id <Apple ID> --team-id 439DFSB44F
# (an app-specific password from account.apple.com › Sign-In and Security). The script never sees the password.
# The ticket is stapled to the DMG and to the exported app (build/dmg/export), so either works offline.
#
# Needs Xcode signed in to the team's account (Settings › Accounts), the "Developer ID Application" certificate in
# the keychain, and XcodeGen. Upload the result with: gh release upload <tag> build/dmg/AstroForecast-<version>.dmg
set -euo pipefail

# A release must carry the lightpollutionmap.info key, or automatic Bortle lookups would be skipped.
"$(cd "$(dirname "$0")" && pwd)/require-lightpollution-key.sh"

# The Apple developer team that signs the app.
TEAM_ID=439DFSB44F
# The certificate the DMG is signed with.
SIGN_IDENTITY="Developer ID Application"
# The repository root.
ROOT=$(cd "$(dirname "$0")/.." && pwd)
# Where the archive, export and DMG go.
OUT="$ROOT/build/dmg"

# The options, with their defaults: the version (from project.yml), the notarization credentials (a keychain
# profile, or an Apple ID that is asked for its password) and whether to notarize.
version=""
profile="${NOTARY_PROFILE:-notary}"
apple_id=""
notarize=1
while [ $# -gt 0 ]; do
    case "$1" in
        --version) version="$2"; shift 2 ;;
        --keychain-profile) profile="$2"; apple_id=""; shift 2 ;;
        --apple-id) apple_id="$2"; shift 2 ;;
        --skip-notarize) notarize=0; shift ;;
        -h|--help) sed -n '10,27p' "$0"; exit 0 ;;
        *) echo "Unknown option: $1 (see --help)" >&2; exit 2 ;;
    esac
done
if [ -z "$version" ]; then
    version=$(sed -n 's/^ *MARKETING_VERSION: *"\{0,1\}\([0-9.]*\)"\{0,1\}.*/\1/p' "$ROOT/project.yml" | head -1)
fi
# notarytool's credential options: the keychain profile, or the Apple ID and team (it asks for the password).
credentials=()
if [ "$notarize" = 1 ]; then
    if [ -n "$apple_id" ]; then
        # notarytool asks for the app-specific password on the terminal, so this way needs one.
        if [ ! -t 0 ]; then
            echo "--apple-id asks for your app-specific password, so run this in a terminal window, or use a" >&2
            echo "keychain profile (see --help)." >&2
            exit 1
        fi
        credentials=(--apple-id "$apple_id" --team-id "$TEAM_ID")
    else
        # Checked now, so missing or stale credentials fail before the build rather than after it.
        if ! xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1; then
            echo "No working notarytool credentials named \"$profile\" in the keychain. Save them once with:" >&2
            echo "  xcrun notarytool store-credentials $profile --apple-id <Apple ID> --team-id $TEAM_ID" >&2
            echo "or use --apple-id, or --skip-notarize to only build and sign." >&2
            exit 1
        fi
        credentials=(--keychain-profile "$profile")
    fi
fi

# Prints a step heading.
step() { printf '\n==> %s\n' "$*"; }

cd "$ROOT"
rm -rf "$OUT"
mkdir -p "$OUT"

step "Generating the Xcode project"
xcodegen generate --quiet

step "Archiving the Mac app (Release, Apple silicon)"
xcodebuild archive -quiet \
    -project AstroForecast.xcodeproj -scheme AstroForecast \
    -destination 'generic/platform=macOS' \
    -archivePath "$OUT/AstroForecast.xcarchive" \
    -allowProvisioningUpdates

step "Exporting with Developer ID signing"
cat > "$OUT/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>developer-id</string>
    <key>teamID</key><string>$TEAM_ID</string>
    <key>signingStyle</key><string>automatic</string>
</dict>
</plist>
EOF
xcodebuild -exportArchive -quiet \
    -archivePath "$OUT/AstroForecast.xcarchive" \
    -exportOptionsPlist "$OUT/ExportOptions.plist" \
    -exportPath "$OUT/export" \
    -allowProvisioningUpdates
# The exported app.
app=$(find "$OUT/export" -maxdepth 1 -name '*.app' | head -1)
[ -n "$app" ] || { echo "The export has no .app" >&2; exit 1; }
codesign --verify --deep --strict "$app"
echo "Signed: $(codesign -dvv "$app" 2>&1 | sed -n 's/^Authority=//p' | head -1)"

step "Building the DMG"
# The DMG, and the folder its contents are staged in.
dmg="$OUT/AstroForecast-$version.dmg"
stage="$OUT/stage"
mkdir -p "$stage"
cp -R "$app" "$stage/"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -volname "Astro Forecast $version" -srcfolder "$stage" -fs HFS+ -format UDZO -ov "$dmg"
# The full name of the Developer ID certificate in the keychain.
identity=$(security find-identity -v -p codesigning | sed -n "s/.*\"\($SIGN_IDENTITY: .*($TEAM_ID)\)\".*/\1/p" | head -1)
[ -n "$identity" ] || { echo "No \"$SIGN_IDENTITY\" certificate for team $TEAM_ID in the keychain" >&2; exit 1; }
codesign --force --timestamp --sign "$identity" "$dmg"

if [ "$notarize" = 1 ]; then
    step "Notarizing (this usually takes a few minutes)"
    xcrun notarytool submit "$dmg" "${credentials[@]}" --wait
    # The ticket covers the DMG and the app inside it, so the exported app takes it too.
    step "Stapling the ticket"
    xcrun stapler staple "$dmg"
    xcrun stapler staple "$app"
    spctl --assess --type open --context context:primary-signature --verbose "$dmg"
    spctl --assess --type execute --verbose "$app"
else
    step "Skipped notarization (--skip-notarize): Gatekeeper will block this DMG on other Macs"
fi

step "Done"
ls -lh "$dmg"
