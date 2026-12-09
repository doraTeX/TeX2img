#!/bin/bash
# Build Release CUI and create the distribution zip (tex2imgcMac{version}.zip).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
DERIVED_DATA="${DERIVED_DATA:-$HOME/Developer/DerivedData/TeX2img}"
PRODUCTS="$DERIVED_DATA/Build/Products/Release"

"$SCRIPT_DIR/build.sh" tex2img Release

VERSION=$(grep 'let tex2imgVersion' "$PROJECT_DIR/Sources/CLI/mainc.swift" \
    | sed 's/.*= "\(.*\)"/\1/')
ZIP="$PRODUCTS/tex2imgcMac${VERSION}.zip"

# Notarization needs a secure timestamp, which the Xcode build does not add.
codesign --force --options runtime --timestamp \
    --preserve-metadata=identifier,entitlements \
    -s "Developer ID Application" "$PRODUCTS/tex2img"

(
    cd "$PRODUCTS"
    rm -f "$ZIP"
    zip "$ZIP" tex2img
)

echo ""
echo "Created: $ZIP"

# A bare executable cannot be stapled; Gatekeeper checks the ticket online.
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
fi