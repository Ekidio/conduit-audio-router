#!/bin/zsh
# Release build: Developer ID signature (hardened runtime), notarization, stapling, DMG.
#
# One-time setup (needs an Apple Developer Program membership):
#   1. Install your "Developer ID Application" certificate in the login keychain.
#   2. Store notarization credentials:
#        xcrun notarytool store-credentials Conduit-notary --apple-id <apple-id> --team-id <TEAMID>
#      (it asks for an app-specific password from appleid.apple.com)
#
# Usage:
#   DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)" ./release.sh
#   optional: NOTARY_PROFILE=Conduit-notary (default)
set -euo pipefail
cd "$(dirname "$0")"

: "${DEVELOPER_ID:?Set DEVELOPER_ID, e.g. \"Developer ID Application: Name (TEAMID)\"}"
NOTARY_PROFILE=${NOTARY_PROFILE:-Conduit-notary}

SIGN_IDENTITY="$DEVELOPER_ID" ./build.sh
APP=build/Conduit.app
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")

echo "→ Signing with hardened runtime"
codesign --force --options runtime --timestamp \
    --entitlements Resources/SysAU.entitlements \
    --sign "$DEVELOPER_ID" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

echo "→ Notarizing the app"
ZIP=build/Conduit-$VERSION.zip
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$APP"

echo "→ Building the DMG"
DMG=build/Conduit-$VERSION.dmg
STAGE=build/dmg
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Conduit $VERSION" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
codesign --force --timestamp --sign "$DEVELOPER_ID" "$DMG"
xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature -v "$DMG" || true

echo "Done: $DMG"
