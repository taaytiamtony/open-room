#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
VERSION="${VERSION:-1.0.0}"
ARCH="$(uname -m)"
BUILD_DIR="$ROOT_DIR/build-linux"
DIST_DIR="$ROOT_DIR/dist"
STAGE_DIR="$DIST_DIR/OpenRoom-${VERSION}-Linux-${ARCH}"
TAR_PATH="$DIST_DIR/OpenRoom-${VERSION}-Linux-${ARCH}.tar.gz"

echo "=== Open Room Linux (${ARCH}) Builder ==="
mkdir -p "$BUILD_DIR" "$DIST_DIR"

if command -v cmake >/dev/null 2>&1; then
    cmake -S "$ROOT_DIR" -B "$BUILD_DIR" -DCMAKE_BUILD_TYPE=Release
    cmake --build "$BUILD_DIR" -j"$(nproc 2>/dev/null || echo 4)"
    APP_BIN="$BUILD_DIR/OpenRoomDesktop"
    TEST_BIN="$BUILD_DIR/OpenRoomDSPTestsCpp"
else
    CXX="${CXX:-c++}"
    echo "CMake not found; building directly with ${CXX}..."
    "$CXX" -std=c++20 -O3 -fno-exceptions -Wall -Wextra \
        -ISources/OpenRoomDSP -ISources/OpenRoomDSP/include \
        -c "$ROOT_DIR/Sources/OpenRoomDSP/AudioEngine.cpp" -o "$BUILD_DIR/AudioEngine.o"
    "$CXX" -std=c++20 -O3 -fno-exceptions -Wall -Wextra \
        -ISources/OpenRoomDSP -ISources/OpenRoomDSP/include \
        -c "$ROOT_DIR/Sources/OpenRoomDSP/openroom_dsp.cpp" -o "$BUILD_DIR/openroom_dsp.o"

    WEBKIT_CFLAGS=""
    WEBKIT_LIBS=""
    if command -v pkg-config >/dev/null 2>&1; then
        if pkg-config --exists webkit2gtk-4.1; then
            WEBKIT_CFLAGS="-DOPENROOM_USE_WEBKITGTK $(pkg-config --cflags webkit2gtk-4.1)"
            WEBKIT_LIBS="$(pkg-config --libs webkit2gtk-4.1)"
        elif pkg-config --exists webkit2gtk-4.0; then
            WEBKIT_CFLAGS="-DOPENROOM_USE_WEBKITGTK $(pkg-config --cflags webkit2gtk-4.0)"
            WEBKIT_LIBS="$(pkg-config --libs webkit2gtk-4.0)"
        fi
    fi

    # shellcheck disable=SC2086
    "$CXX" -std=c++20 -O2 -Wall -Wextra $WEBKIT_CFLAGS \
        -I"$ROOT_DIR/Sources/OpenRoomDSP/include" -I"$ROOT_DIR/Sources/OpenRoomDSP" -I"$ROOT_DIR/CrossPlatform/src" \
        "$ROOT_DIR/CrossPlatform/src/main.cpp" "$BUILD_DIR/AudioEngine.o" "$BUILD_DIR/openroom_dsp.o" \
        -lpthread -ldl $WEBKIT_LIBS -o "$BUILD_DIR/OpenRoomDesktop"

    "$CXX" -std=c++20 -O2 -Wall -Wextra \
        -I"$ROOT_DIR/Sources/OpenRoomDSP/include" -I"$ROOT_DIR/Sources/OpenRoomDSP" -I"$ROOT_DIR/CrossPlatform/src" \
        "$ROOT_DIR/Tests/OpenRoomDSPTestsCpp/main.cpp" "$BUILD_DIR/AudioEngine.o" "$BUILD_DIR/openroom_dsp.o" \
        -lpthread -ldl -o "$BUILD_DIR/OpenRoomDSPTestsCpp"

    APP_BIN="$BUILD_DIR/OpenRoomDesktop"
    TEST_BIN="$BUILD_DIR/OpenRoomDSPTestsCpp"
fi

echo "[Test] Running OpenRoomDSPTestsCpp..."
"$TEST_BIN"

echo "[Package] Staging Linux archive..."
rm -rf "$STAGE_DIR" "$TAR_PATH"
mkdir -p "$STAGE_DIR/bin" "$STAGE_DIR/share/open-room/ui" "$STAGE_DIR/share/applications"

cp "$APP_BIN" "$STAGE_DIR/bin/open-room"
chmod +x "$STAGE_DIR/bin/open-room"
cp -R "$ROOT_DIR/CrossPlatform/ui/"* "$STAGE_DIR/share/open-room/ui/"
cp "$ROOT_DIR/LICENSE" "$STAGE_DIR/LICENSE"
cp "$ROOT_DIR/docs/CROSS_PLATFORM.md" "$STAGE_DIR/README-LINUX.md"

cat > "$STAGE_DIR/open-room.sh" <<'EOF'
#!/usr/bin/env bash
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec "$DIR/bin/open-room" --ui-dir "$DIR/share/open-room/ui" "$@"
EOF
chmod +x "$STAGE_DIR/open-room.sh"

cat > "$STAGE_DIR/share/applications/open-room.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Open Room DAW
Comment=Open-source FL Studio-inspired DAW with C++20 DSP Engine
Exec=open-room
Categories=AudioVideo;Audio;Music;
Terminal=false
EOF

tar -C "$DIST_DIR" -czf "$TAR_PATH" "$(basename "$STAGE_DIR")"
echo "=== LINUX BUILD COMPLETE ==="
ls -lh "$TAR_PATH"
