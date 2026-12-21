#!/usr/bin/env bash
set -euo pipefail

# Open Room — Signed & Notarized macOS Universal Release Builder
#
# Modes:
#   ./scripts/build_signed_notarized.sh --prepare-only [--native-only] [--skip-tests]
#       Builds and audits the clean unsigned Universal .app bundle without touching
#       certificates, keys, or Apple credentials.
#
#   NOTARY_PROFILE="<keychain-profile>" \
#   SIGN_IDENTITY="Developer ID Application: <Name> (<TEAMID>)" \
#   ./scripts/build_signed_notarized.sh [--native-only] [--skip-tests]
#       Builds, Hardened-Runtime signs, notarizes, staples, packages into DMG,
#       signs/notarizes/staples the DMG, and verifies with codesign, stapler, and spctl.
#
# Notes:
#   - Never creates certificates/keys, never prompts for credentials, never falls back to ad-hoc signing.
#   - Never bypasses macOS Gatekeeper / system warnings.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
BUILD_ASSETS_DIR="$DIST_DIR/build_assets"
STAGING_DIR="$DIST_DIR/dmg_staging"
ENTITLEMENTS_FILE="$ROOT_DIR/entitlements/OpenRoom.entitlements"

APP_NAME="${APP_NAME:-Open Room}"
EXEC_NAME="${EXEC_NAME:-OpenRoom}"
BUNDLE_ID="${BUNDLE_ID:-com.openroom.daw}"
VERSION="${VERSION:-1.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-10}"

BUILD_UNIVERSAL=true
DMG_ARCH_LABEL="Universal"
PREPARE_ONLY=false
SKIP_TESTS=false

for arg in "$@"; do
    case "$arg" in
        --prepare-only)
            PREPARE_ONLY=true
            ;;
        --native-only)
            BUILD_UNIVERSAL=false
            DMG_ARCH_LABEL="$(uname -m)"
            ;;
        --skip-tests)
            SKIP_TESTS=true
            ;;
        -h|--help)
            sed -n '3,21p' "$0"
            exit 0
            ;;
        *)
            echo "Unknown argument: $arg" >&2
            exit 1
            ;;
    esac
done

APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
APP_NOTARY_ZIP="$DIST_DIR/${EXEC_NAME}-${VERSION}-macOS-${DMG_ARCH_LABEL}-app.zip"
DMG_NAME="OpenRoom-${VERSION}-macOS-${DMG_ARCH_LABEL}-Notarized.dmg"
DMG_PATH="$DIST_DIR/$DMG_NAME"

# Validate prerequisites before doing expensive work in full release mode
SIGN_IDENTITY="${SIGN_IDENTITY:-}"
NOTARY_PROFILE="${NOTARY_PROFILE:-}"

if [[ "$PREPARE_ONLY" == "false" ]]; then
    if [[ -z "$SIGN_IDENTITY" ]]; then
        mapfile_identities=()
        while IFS= read -r line; do
            [[ -n "$line" ]] && mapfile_identities+=("$line")
        done < <(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p')

        if [[ "${#mapfile_identities[@]}" -eq 1 ]]; then
            SIGN_IDENTITY="${mapfile_identities[0]}"
        elif [[ "${#mapfile_identities[@]}" -gt 1 ]]; then
            echo "ERROR: Multiple 'Developer ID Application' identities found. Set SIGN_IDENTITY explicitly:" >&2
            printf '  %s\n' "${mapfile_identities[@]}" >&2
            exit 2
        else
            echo "ERROR: No valid 'Developer ID Application' certificate found in Keychain." >&2
            echo "       Install your Developer ID Application certificate (requires Apple Developer Program)," >&2
            echo "       or run with --prepare-only to build & audit the unsigned bundle." >&2
            exit 2
        fi
    fi

    if [[ "$SIGN_IDENTITY" != "Developer ID Application:"* ]]; then
        echo "ERROR: SIGN_IDENTITY must be a 'Developer ID Application: ...' certificate (got: $SIGN_IDENTITY)." >&2
        echo "       'Apple Development' and ad-hoc ('-') signatures cannot be notarized." >&2
        exit 2
    fi

    if [[ -z "$NOTARY_PROFILE" ]]; then
        echo "ERROR: NOTARY_PROFILE is not set." >&2
        echo "       Store your Apple notarization credentials once with:" >&2
        echo "         xcrun notarytool store-credentials \"open-room-notary\" --apple-id \"<email>\" --team-id \"<TEAMID>\"" >&2
        echo "       (or with --key / --key-id / --issuer for an App Store Connect API key)," >&2
        echo "       then re-run with NOTARY_PROFILE=\"open-room-notary\"." >&2
        exit 2
    fi
fi

if [[ ! -f "$ENTITLEMENTS_FILE" ]]; then
    echo "ERROR: Missing entitlements file: $ENTITLEMENTS_FILE" >&2
    exit 1
fi
plutil -lint "$ENTITLEMENTS_FILE" >/dev/null

echo "=== Open Room Signed & Notarized macOS Builder ==="
echo "Project root : $ROOT_DIR"
echo "Mode         : $( [[ "$PREPARE_ONLY" == "true" ]] && echo "PREPARE-ONLY (unsigned staging & audit)" || echo "FULL SIGNED + NOTARIZED RELEASE" )"
echo "Universal    : $BUILD_UNIVERSAL ($DMG_ARCH_LABEL)"
echo "Bundle ID    : $BUNDLE_ID"
echo "Version      : $VERSION ($BUILD_NUMBER)"
echo "Entitlements : $ENTITLEMENTS_FILE"
if [[ "$PREPARE_ONLY" == "false" ]]; then
    echo "Identity     : $SIGN_IDENTITY"
    echo "Notary Prof. : $NOTARY_PROFILE"
fi
echo ""

cd "$ROOT_DIR"

# 1. Run DSP unit tests
if [[ "$SKIP_TESTS" == "false" ]]; then
    echo "[1/9] Running DSP test suite..."
    swift run OpenRoomDSPTests
else
    echo "[1/9] Skipping DSP test suite (--skip-tests)."
fi

# 2. Prepare directories & clean previous outputs for this run
echo "[2/9] Generating OpenRoom.icns and DMG background..."
mkdir -p "$DIST_DIR" "$BUILD_ASSETS_DIR"
rm -rf "$APP_BUNDLE" "$STAGING_DIR" "$APP_NOTARY_ZIP" "$DMG_PATH" "$DIST_DIR/universal"

swift "$ROOT_DIR/Assets/generate_icon.swift" "$BUILD_ASSETS_DIR"
iconutil -c icns "$BUILD_ASSETS_DIR/OpenRoom.iconset" -o "$BUILD_ASSETS_DIR/OpenRoom.icns"

# 3. Compile Release Binary
echo "[3/9] Compiling Release binary..."
if [[ "$BUILD_UNIVERSAL" == "true" ]]; then
    swift build -c release --arch arm64
    swift build -c release --arch x86_64
    ARM_BIN="$ROOT_DIR/.build/arm64-apple-macosx/release/$EXEC_NAME"
    X64_BIN="$ROOT_DIR/.build/x86_64-apple-macosx/release/$EXEC_NAME"
    mkdir -p "$DIST_DIR/universal"
    lipo -create "$ARM_BIN" "$X64_BIN" -output "$DIST_DIR/universal/$EXEC_NAME"
    FINAL_BIN="$DIST_DIR/universal/$EXEC_NAME"
else
    swift build -c release
    FINAL_BIN="$(swift build -c release --show-bin-path)/$EXEC_NAME"
fi

echo "      Mach-O architectures: $(lipo -info "$FINAL_BIN")"

# 4. Audit dynamic library linkage (catch Homebrew / /usr/local / @rpath dylibs that break notarization)
echo "[4/9] Auditing dynamic library dependencies..."
NON_SYSTEM_LIBS="$(otool -L "$FINAL_BIN" | grep -E '^[[:space:]]+' | awk '{print $1}' | grep -vE '^(/System/Library/|/usr/lib/)' || true)"
if [[ -n "$NON_SYSTEM_LIBS" ]]; then
    echo "ERROR: Found non-system linked libraries that must be bundled and signed separately:" >&2
    printf '  %s\n' "$NON_SYSTEM_LIBS" >&2
    exit 1
fi
echo "      [OK] Links strictly against macOS system frameworks and /usr/lib."

# 5. Assemble clean Open Room.app bundle (COPYFILE_DISABLE avoids stray resource forks)
echo "[5/9] Assembling ${APP_NAME}.app..."
export COPYFILE_DISABLE=1
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp -X "$FINAL_BIN" "$APP_BUNDLE/Contents/MacOS/$EXEC_NAME"
chmod 755 "$APP_BUNDLE/Contents/MacOS/$EXEC_NAME"
cp -X "$BUILD_ASSETS_DIR/OpenRoom.icns" "$APP_BUNDLE/Contents/Resources/OpenRoom.icns"

cat > "$APP_BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>${EXEC_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>OpenRoom</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.music</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSMicrophoneUsageDescription</key>
    <string>Open Room needs access to your microphone and audio interface inputs to record audio tracks and vocal takes.</string>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
EOF

plutil -lint "$APP_BUNDLE/Contents/Info.plist" >/dev/null
rm -rf "$DIST_DIR/universal"

if [[ "$PREPARE_ONLY" == "true" ]]; then
    echo ""
    echo "=== PREPARE-ONLY COMPLETE ==="
    echo "Unsigned bundle ready at: $APP_BUNDLE"
    echo "Next steps (user action required):"
    echo "  1. Install a valid 'Developer ID Application' certificate in Keychain."
    echo "  2. Store notarization credentials via 'xcrun notarytool store-credentials'."
    echo "  3. Run: NOTARY_PROFILE=\"<profile>\" ./scripts/build_signed_notarized.sh"
    exit 0
fi

# 6. Sign Open Room.app with Developer ID Application + Hardened Runtime + Secure Timestamp
echo "[6/9] Signing ${APP_NAME}.app with Hardened Runtime..."
codesign \
    --force \
    --options runtime \
    --timestamp \
    --entitlements "$ENTITLEMENTS_FILE" \
    --sign "$SIGN_IDENTITY" \
    "$APP_BUNDLE"

codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"
codesign -dvvv "$APP_BUNDLE" 2>&1 | grep -E '^(Authority|TeamIdentifier|Timestamp|CodeDirectory|Identifier)=' || true

# 7. Notarize & staple Open Room.app (so extracted .app passes offline Gatekeeper too)
echo "[7/9] Notarizing and stapling ${APP_NAME}.app..."
ditto -c -k --keepParent "$APP_BUNDLE" "$APP_NOTARY_ZIP"
xcrun notarytool submit "$APP_NOTARY_ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
rm -f "$APP_NOTARY_ZIP"
xcrun stapler staple "$APP_BUNDLE"
xcrun stapler validate "$APP_BUNDLE"

# 8. Package into compressed DMG (clean layout, no Gatekeeper bypass instructions)
echo "[8/9] Building, signing, notarizing, and stapling DMG..."
mkdir -p "$STAGING_DIR/.background"
ditto "$APP_BUNDLE" "$STAGING_DIR/${APP_NAME}.app"
ln -s /Applications "$STAGING_DIR/Applications"
cp -X "$BUILD_ASSETS_DIR/dmg_background.png" "$STAGING_DIR/.background/background.png"

RW_DMG="$DIST_DIR/temp_rw.dmg"
rm -f "$RW_DMG"

hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDRW \
    -fs HFS+ \
    "$RW_DMG"

MOUNT_DIR="$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG" | awk '/Volumes\// {for(i=3;i<=NF;i++) printf "%s%s", $i, (i<NF?" ":""); print ""}' | head -n 1)"
if [[ -n "$MOUNT_DIR" && -d "$MOUNT_DIR" ]]; then
    osascript <<APPLESCRIPT || true
tell application "Finder"
    tell disk "$APP_NAME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {200, 150, 840, 550}
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 96
        try
            set background picture of viewOptions to file ".background:background.png"
        end try
        set position of item "${APP_NAME}.app" of container window to {165, 195}
        set position of item "Applications" of container window to {475, 195}
        close
        open
        update without registering applications
        delay 1
        close
    end tell
end tell
APPLESCRIPT
    sync
    hdiutil detach "$MOUNT_DIR" -quiet || hdiutil detach "$MOUNT_DIR" -force -quiet || true
fi

hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$DMG_PATH"
rm -f "$RW_DMG"
rm -rf "$STAGING_DIR"

codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG_PATH"
codesign --verify --verbose=2 "$DMG_PATH"

xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG_PATH"
xcrun stapler validate "$DMG_PATH"

# 9. Final Gatekeeper & Integrity Verification
echo "[9/9] Final Gatekeeper & signature verification..."
spctl --assess --type execute -vvv "$APP_BUNDLE"
spctl --assess --type open --context context:primary-signature -vvv "$DMG_PATH"

echo ""
echo "=== SIGNED & NOTARIZED RELEASE COMPLETE ==="
ls -lh "$DMG_PATH"
shasum -a 256 "$DMG_PATH"
echo "App bundle : $APP_BUNDLE"
echo "DMG archive: $DMG_PATH"
