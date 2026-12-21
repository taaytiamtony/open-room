#!/usr/bin/env bash
set -euo pipefail

# Read-only preflight check for macOS Developer ID signing & notarization.
# Does not create certificates/keys, does not prompt for credentials, and does not install software.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ENTITLEMENTS_FILE="$ROOT_DIR/entitlements/OpenRoom.entitlements"

MISSING_TOOLS=0
MISSING_USER_PREREQS=0

echo "=== Open Room macOS Signing & Notarization Preflight ==="
echo "Repository   : $ROOT_DIR"
echo "macOS        : $(sw_vers -productVersion) ($(uname -m))"
echo ""

echo "[1/4] Required CLI tools"
for tool in swift lipo iconutil codesign hdiutil ditto spctl plutil otool shasum; do
    if command -v "$tool" >/dev/null 2>&1; then
        printf "  [OK]   %-12s -> %s\n" "$tool" "$(command -v "$tool")"
    else
        printf "  [FAIL] %-12s -> missing\n" "$tool"
        MISSING_TOOLS=1
    fi
done

for xc_tool in notarytool stapler; do
    if path="$(xcrun --find "$xc_tool" 2>/dev/null)"; then
        printf "  [OK]   %-12s -> %s\n" "xcrun $xc_tool" "$path"
    else
        printf "  [FAIL] %-12s -> missing\n" "xcrun $xc_tool"
        MISSING_TOOLS=1
    fi
done

echo ""
echo "[2/4] Entitlements file"
if [[ -f "$ENTITLEMENTS_FILE" ]]; then
    if plutil -lint "$ENTITLEMENTS_FILE" >/dev/null 2>&1; then
        echo "  [OK]   Valid plist: $ENTITLEMENTS_FILE"
    else
        echo "  [FAIL] Invalid plist: $ENTITLEMENTS_FILE"
        MISSING_TOOLS=1
    fi
else
    echo "  [FAIL] Missing: $ENTITLEMENTS_FILE"
    MISSING_TOOLS=1
fi

echo ""
echo "[3/4] Keychain Developer ID Application signing identity"
IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null || true)"
DEV_ID_LINES="$(printf "%s\n" "$IDENTITIES" | grep 'Developer ID Application:' || true)"

if [[ -n "$DEV_ID_LINES" ]]; then
    echo "  [OK]   Found Developer ID Application identity:"
    printf "%s\n" "$DEV_ID_LINES" | sed 's/^/         /'
else
    echo "  [WAIT] No valid 'Developer ID Application' certificate with private key found in Keychain."
    OTHER_IDS="$(printf "%s\n" "$IDENTITIES" | grep -E '^\s+[0-9]+\)' || true)"
    if [[ -n "$OTHER_IDS" ]]; then
        echo "         Currently installed identities (cannot be used for public notarization):"
        printf "%s\n" "$OTHER_IDS" | sed 's/^/         /'
    fi
    MISSING_USER_PREREQS=1
fi

if security find-certificate -c "Developer ID Certification Authority" -a >/dev/null 2>&1; then
    echo "  [OK]   Apple 'Developer ID Certification Authority' intermediate cert is present."
else
    echo "  [WARN] Apple 'Developer ID Certification Authority' intermediate cert not found in Keychain."
fi

echo ""
echo "[4/4] Apple Notary Service credentials profile"
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    echo "  [INFO] NOTARY_PROFILE is set to: $NOTARY_PROFILE"
    echo "         (Will be used by 'xcrun notarytool submit --keychain-profile \"$NOTARY_PROFILE\"')"
else
    echo "  [WAIT] NOTARY_PROFILE environment variable is not set."
    echo "         After storing your credentials with 'xcrun notarytool store-credentials <profile>',"
    echo "         export NOTARY_PROFILE=<profile> before running scripts/build_signed_notarized.sh."
    MISSING_USER_PREREQS=1
fi

echo ""
if [[ "$MISSING_TOOLS" -ne 0 ]]; then
    echo "RESULT: Missing required local tools or invalid entitlements."
    exit 1
elif [[ "$MISSING_USER_PREREQS" -ne 0 ]]; then
    echo "RESULT: Local toolchain is ready, but user action is required (Developer ID certificate and/or NOTARY_PROFILE)."
    exit 2
else
    echo "RESULT: Ready for signed & notarized macOS release build."
    exit 0
fi
