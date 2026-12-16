#!/bin/bash
# Build Release CUI and create the distribution zip (tex2imgcMac{version}.zip).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
DERIVED_DATA="${DERIVED_DATA:-$HOME/Developer/DerivedData/TeX2img}"
PRODUCTS="$DERIVED_DATA/Build/Products/Release"

"$SCRIPT_DIR/build.sh" tex2img Release

banner=$("$PRODUCTS/tex2img" --version)
if [[ ! "$banner" =~ ^tex2img[[:space:]]Ver\.([0-9]+(\.[0-9]+)*)$ ]]; then
    echo "ERROR: Unexpected tex2img version: $banner" >&2
    exit 1
fi
VERSION=${BASH_REMATCH[1]}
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
