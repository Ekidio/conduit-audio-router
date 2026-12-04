#!/bin/zsh
# Lefordítja az appot (Conduit – Audio Router; a forrás neve SysAU) és .app bundle-t készít: build/Conduit.app
# Aláírás: SIGN_IDENTITY, ha meg van adva; különben a setup-signing.sh által készített "SysAU Dev"
# (stabil aláírás → a macOS megjegyzi a hangfelvételi engedélyt); ha az sincs, ad-hoc ("-").
set -euo pipefail
cd "$(dirname "$0")"

CONFIG=${CONFIG:-release}
swift build -c "$CONFIG"
BIN_DIR=$(swift build -c "$CONFIG" --show-bin-path)

APP=build/Conduit.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/SysAU" "$APP/Contents/MacOS/Conduit"
# Minimum macOS 14.5 (Package.swift), de az SDK-bélyeg a valódi SDK legyen: a SwiftPM a minimumot írná be
# SDK-nak is, és akkor a macOS 26+ régi (kompatibilitási) megjelenéssel futtatná az appot.
MIN_OS=14.5
SDK_VER=$(xcrun --sdk macosx --show-sdk-version)
xcrun vtool -set-build-version macos "$MIN_OS" "$SDK_VER" -replace -output "$APP/Contents/MacOS/Conduit" "$APP/Contents/MacOS/Conduit"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"   # Tools/make_icon.swift
cp -R Resources/Fonts "$APP/Contents/Resources/Fonts"   # a DAWEKI betűi (Tools/make_fonts.py), OFL

DEV_KC="$HOME/Library/Keychains/sysau-dev.keychain-db"
DEV_PASS="$HOME/.config/sysau/keychain-pass"
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
    codesign --force --sign "$SIGN_IDENTITY" "$APP"
elif [[ -f "$DEV_KC" && -f "$DEV_PASS" ]]; then
    security unlock-keychain -p "$(cat "$DEV_PASS")" "$DEV_KC"
    codesign --force --sign "SysAU Dev" --keychain "$DEV_KC" "$APP"
else
    echo "Figyelem: ad-hoc aláírás (futtasd egyszer: ./setup-signing.sh)" >&2
    codesign --force --sign - "$APP"
fi
echo "Kész: $APP"
