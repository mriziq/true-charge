#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

VERSION="${VERSION:-1.0.0}"
DERIVED_DATA="$ROOT/build"
APP="$DERIVED_DATA/Build/Products/Release/TrueCharge.app"
OUTPUT_DIR="$ROOT/dist"
DMG_PATH="$OUTPUT_DIR/TrueCharge-${VERSION}.dmg"

echo "==> Building True Charge ${VERSION} (Release)"
xcodebuild \
  -project TrueCharge.xcodeproj \
  -scheme TrueCharge \
  -configuration Release \
  -derivedDataPath "$DERIVED_DATA" \
  build

if [[ ! -d "$APP" ]]; then
  echo "Build did not produce $APP" >&2
  exit 1
fi

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

echo "==> Staging DMG contents"
cp -R "$APP" "$STAGE/True Charge.app"
ln -s /Applications "$STAGE/Applications"

mkdir -p "$OUTPUT_DIR"
rm -f "$DMG_PATH"

echo "==> Creating $DMG_PATH"
hdiutil create \
  -volname "True Charge ${VERSION}" \
  -srcfolder "$STAGE" \
  -ov \
  -format UDZO \
  "$DMG_PATH" >/dev/null

echo "==> Done"
shasum -a 256 "$DMG_PATH"
ls -lh "$DMG_PATH"
