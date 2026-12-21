#!/usr/bin/env bash
set -euo pipefail

# Zero-CMake local verification script for Cross-Platform C++20 DSP + Desktop Bridge.
# Works with Apple Clang (macOS) or GCC/Clang (Linux).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD_DIR="$ROOT_DIR/.build-crossplatform"
CXX="${CXX:-clang++}"

mkdir -p "$BUILD_DIR"

echo "=== [1/4] Compiling OpenRoomDSP (C++20, forcing portable WAV/AIFF decoder) ==="
"$CXX" -std=c++20 -O3 -fno-exceptions -Wall -Wextra -DOPENROOM_FORCE_PORTABLE_DECODER \
    -I"$ROOT_DIR/Sources/OpenRoomDSP" -I"$ROOT_DIR/Sources/OpenRoomDSP/include" \
    -c "$ROOT_DIR/Sources/OpenRoomDSP/AudioEngine.cpp" -o "$BUILD_DIR/AudioEngine.o"

"$CXX" -std=c++20 -O3 -fno-exceptions -Wall -Wextra -DOPENROOM_FORCE_PORTABLE_DECODER \
    -I"$ROOT_DIR/Sources/OpenRoomDSP" -I"$ROOT_DIR/Sources/OpenRoomDSP/include" \
    -c "$ROOT_DIR/Sources/OpenRoomDSP/openroom_dsp.cpp" -o "$BUILD_DIR/openroom_dsp.o"

PLATFORM_LIBS=""
if [[ "$(uname -s)" == "Darwin" ]]; then
    PLATFORM_LIBS="-framework AudioToolbox -framework CoreAudio -framework CoreFoundation"
else
    PLATFORM_LIBS="-lpthread -ldl"
fi

echo "=== [2/4] Building & Running C++20 Cross-Platform DSP Test Suite ==="
# shellcheck disable=SC2086
"$CXX" -std=c++20 -O2 -Wall -Wextra -DOPENROOM_FORCE_PORTABLE_DECODER \
    -I"$ROOT_DIR/Sources/OpenRoomDSP" -I"$ROOT_DIR/Sources/OpenRoomDSP/include" -I"$ROOT_DIR/CrossPlatform/src" \
    "$ROOT_DIR/Tests/OpenRoomDSPTestsCpp/main.cpp" "$BUILD_DIR/AudioEngine.o" "$BUILD_DIR/openroom_dsp.o" \
    $PLATFORM_LIBS -o "$BUILD_DIR/OpenRoomDSPTestsCpp"

"$BUILD_DIR/OpenRoomDSPTestsCpp"

echo "=== [3/4] Building OpenRoomDesktop Host ==="
# shellcheck disable=SC2086
"$CXX" -std=c++20 -O2 -Wall -Wextra -DOPENROOM_FORCE_PORTABLE_DECODER \
    -I"$ROOT_DIR/Sources/OpenRoomDSP" -I"$ROOT_DIR/Sources/OpenRoomDSP/include" -I"$ROOT_DIR/CrossPlatform/src" \
    "$ROOT_DIR/CrossPlatform/src/main.cpp" "$BUILD_DIR/AudioEngine.o" "$BUILD_DIR/openroom_dsp.o" \
    $PLATFORM_LIBS -o "$BUILD_DIR/OpenRoomDesktop"

echo "=== [4/4] Validating UI JS Syntax & Running End-to-End Bridge API Tests ==="
NODE_BIN="$(command -v node || echo /opt/homebrew/bin/node)"
if [[ -x "$NODE_BIN" ]]; then
    "$NODE_BIN" --check "$ROOT_DIR/CrossPlatform/ui/app.js"
    "$NODE_BIN" "$ROOT_DIR/Tests/CrossPlatformIntegration/test_desktop_api.mjs" \
        "$BUILD_DIR/OpenRoomDesktop" "$ROOT_DIR/CrossPlatform/ui"
else
    echo "Node.js not found — skipping JS syntax check & HTTP API integration test."
fi

echo "=== ALL CROSS-PLATFORM CHECKS PASSED ==="
