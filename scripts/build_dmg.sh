#!/usr/bin/env bash
set -euo pipefail

# Open Room Project — macOS .app + Ad-Hoc Sign + Distributable .dmg Builder
# Works with zero paid Apple Developer account ($0/year).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
BUILD_ASSETS_DIR="$DIST_DIR/build_assets"
STAGING_DIR="$DIST_DIR/dmg_staging"

APP_NAME="Open Room"
EXEC_NAME="OpenRoom"
BUNDLE_ID="com.openroom.daw"
VERSION="1.0.0"
BUILD_NUMBER="10"
DMG_ARCH_LABEL="Universal"
BUILD_UNIVERSAL=true

if [[ "${1:-}" == "--native-only" ]]; then
    BUILD_UNIVERSAL=false
    DMG_ARCH_LABEL="$(uname -m)"
fi

APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
DMG_NAME="OpenRoom-${VERSION}-macOS-${DMG_ARCH_LABEL}.dmg"
DMG_PATH="$DIST_DIR/$DMG_NAME"

echo "=== Open Room macOS Release Builder ==="
echo "Project root : $ROOT_DIR"
echo "Universal    : $BUILD_UNIVERSAL"
echo "Output DMG   : $DMG_PATH"

mkdir -p "$DIST_DIR" "$BUILD_ASSETS_DIR"
rm -rf "$APP_BUNDLE" "$STAGING_DIR" "$DMG_PATH"

# 1. Generate high-res liquid-glass .icns app icon & DMG installer background
echo "[1/6] Generating OpenRoom.icns and DMG background..."
swift "$ROOT_DIR/Assets/generate_icon.swift" "$BUILD_ASSETS_DIR"
iconutil -c icns "$BUILD_ASSETS_DIR/OpenRoom.iconset" -o "$BUILD_ASSETS_DIR/OpenRoom.icns"

# 2. Build Release Binary (Universal arm64 + x86_64 or native-only)
echo "[2/6] Compiling Release binary..."
cd "$ROOT_DIR"

if [[ "$BUILD_UNIVERSAL" == "true" ]]; then
    swift build -c release --arch arm64
    swift build -c release --arch x86_64
    ARM_BIN="$ROOT_DIR/.build/arm64-apple-macosx/release/$EXEC_NAME"
    X64_BIN="$ROOT_DIR/.build/x86_64-apple-macosx/release/$EXEC_NAME"
    mkdir -p "$DIST_DIR/universal"
    lipo -create "$ARM_BIN" "$X64_BIN" -output "$DIST_DIR/universal/$EXEC_NAME"
    FINAL_BIN="$DIST_DIR/universal/$EXEC_NAME"
    echo "Universal binary verified:"
    lipo -info "$FINAL_BIN"
else
    swift build -c release
    FINAL_BIN="$(swift build -c release --show-bin-path)/$EXEC_NAME"
    lipo -info "$FINAL_BIN"
fi

# 3. Assemble Open Room.app bundle
echo "[3/6] Assembling ${APP_NAME}.app..."
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$FINAL_BIN" "$APP_BUNDLE/Contents/MacOS/$EXEC_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$EXEC_NAME"
cp "$BUILD_ASSETS_DIR/OpenRoom.icns" "$APP_BUNDLE/Contents/Resources/OpenRoom.icns"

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

# 4. Ad-Hoc Code Sign (no paid Apple Developer certificate needed)
echo "[4/6] Applying ad-hoc code signature..."
codesign --force --deep --sign - "$APP_BUNDLE"
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"

# 5. Prepare DMG staging folder with /Applications symlink + HOW_TO_OPEN.txt + background
echo "[5/6] Staging DMG contents..."
mkdir -p "$STAGING_DIR/.background"
cp -R "$APP_BUNDLE" "$STAGING_DIR/${APP_NAME}.app"
ln -s /Applications "$STAGING_DIR/Applications"
cp "$BUILD_ASSETS_DIR/dmg_background.png" "$STAGING_DIR/.background/background.png"

cat > "$STAGING_DIR/HOW_TO_OPEN.txt" <<'EOF'
================================================================
  OPEN ROOM DAW — КАК ОТКРЫТЬ НА MAC (HOW TO OPEN ON macOS)
================================================================

Open Room — бесплатный open-source проект без платной подписи
Apple Developer ($99/год), поэтому при первом запуске macOS
Gatekeeper может показать предупреждение о «неизвестном разработчике».

СПОСОБ 1 (рекомендуемый, через Finder):
1. Перетащите «Open Room.app» в папку Applications (Программы).
2. Откройте папку «Программы», нажмите ПРАВОЙ кнопкой мыши
   на «Open Room.app» → «Открыть» (Open).
3. Если macOS всё равно блокирует запуск (macOS Sequoia / Tahoe):
   откройте Системные настройки → Конфиденциальность и безопасность
   (Privacy & Security) → прокрутите вниз и нажмите «Всё равно открыть»
   (Open Anyway).

СПОСОБ 2 (одна команда в Терминале):
После копирования в «Программы» выполните:

    xattr -cr "/Applications/Open Room.app"

После этого приложение будет открываться обычным двойным кликом.

----------------------------------------------------------------
ENGLISH:
1. Drag "Open Room.app" into the Applications folder.
2. Right-click "Open Room.app" in Applications -> Open.
   (On macOS Sequoia/Tahoe: System Settings -> Privacy & Security
   -> click "Open Anyway".)
3. Or run once in Terminal:
   xattr -cr "/Applications/Open Room.app"
================================================================
EOF

# 6. Build compressed .dmg via hdiutil (with Finder layout styling when GUI is available)
echo "[6/6] Packing compressed DMG..."
RW_DMG="$DIST_DIR/temp_rw.dmg"
rm -f "$RW_DMG"

hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDRW \
    -fs HFS+ \
    "$RW_DMG"

# Attempt Finder visual layout styling (non-fatal if running in headless CI)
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
        set position of item "HOW_TO_OPEN.txt" of container window to {320, 325}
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
rm -rf "$STAGING_DIR" "$DIST_DIR/universal"

echo ""
echo "=== BUILD COMPLETE ==="
ls -lh "$DMG_PATH"
echo "App bundle : $APP_BUNDLE"
echo "DMG archive: $DMG_PATH"
