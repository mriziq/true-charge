#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

DERIVED_DATA="$ROOT/build"
APP="$DERIVED_DATA/Build/Products/Release/TrueCharge.app"
OUTPUT_DIR="$ROOT/dist"

echo "==> Building True Charge (Release)"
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

VERSION="${VERSION:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")}"
DMG_PATH="$OUTPUT_DIR/TrueCharge-${VERSION}.dmg"

# Prefer an explicit identity, otherwise use the first Developer ID Application
# identity in the keychain. Without one, the app stays ad-hoc signed.
IDENTITY="${CODE_SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]]; then
  IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null \
    | sed -n 's/.*"\(Developer ID Application:.*\)"/\1/p' \
    | head -n 1 || true)"
fi

if [[ -n "$IDENTITY" ]]; then
  echo "==> Signing app with: $IDENTITY"
  codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
  codesign --verify --deep --strict --verbose=2 "$APP"
else
  echo "==> No Developer ID Application identity found; app remains ad-hoc signed."
fi

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

echo "==> Staging DMG contents"
cp -R "$APP" "$STAGE/True Charge.app"
ln -s /Applications "$STAGE/Applications"

# Notarization credentials can come from a notarytool keychain profile
# (NOTARY_PROFILE), or from APPLE_ID + APP_SPECIFIC_PASSWORD + APPLE_TEAM_ID/TEAM_ID.
NOTARY_PROFILE="${NOTARY_PROFILE:-}"
TEAM_ID="${APPLE_TEAM_ID:-${TEAM_ID:-}}"
NOTARY_ARGS=()
if [[ -n "$NOTARY_PROFILE" ]]; then
  NOTARY_ARGS=(--keychain-profile "$NOTARY_PROFILE")
elif [[ -n "${APPLE_ID:-}" && -n "${APP_SPECIFIC_PASSWORD:-}" && -n "$TEAM_ID" ]]; then
  NOTARY_ARGS=(--apple-id "$APPLE_ID" --password "$APP_SPECIFIC_PASSWORD" --team-id "$TEAM_ID")
fi

notarize_and_staple() {
  local target="$1"
  echo "==> Submitting $target for notarization"
  xcrun notarytool submit "$target" "${NOTARY_ARGS[@]}" --wait
}

if [[ ${#NOTARY_ARGS[@]} -gt 0 && -n "$IDENTITY" ]]; then
  echo "==> Notarizing app"
  NOTARY_STAGE="$(mktemp -d)"
  ditto -c -k --keepParent "$STAGE/True Charge.app" "$NOTARY_STAGE/TrueCharge.zip"
  notarize_and_staple "$NOTARY_STAGE/TrueCharge.zip"
  xcrun stapler staple "$STAGE/True Charge.app"
  rm -rf "$NOTARY_STAGE"
else
  echo "==> Skipping notarization (no notary credentials or no Developer ID identity)."
  echo "    To notarize: xcrun notarytool store-credentials \"true-charge\" --apple-id <you@example.com> --team-id <TEAMID> --password <app-specific-password>"
  echo "    then run: NOTARY_PROFILE=true-charge ./scripts/build-dmg.sh"
fi

mkdir -p "$OUTPUT_DIR"
rm -f "$DMG_PATH"

echo "==> Creating $DMG_PATH"
hdiutil create \
  -volname "True Charge ${VERSION}" \
  -srcfolder "$STAGE" \
  -ov \
  -format UDZO \
  "$DMG_PATH" >/dev/null

if [[ -n "$IDENTITY" ]]; then
  echo "==> Signing disk image"
  codesign --force --timestamp --sign "$IDENTITY" "$DMG_PATH"
fi

if [[ ${#NOTARY_ARGS[@]} -gt 0 && -n "$IDENTITY" ]]; then
  echo "==> Notarizing disk image"
  notarize_and_staple "$DMG_PATH"
  xcrun stapler staple "$DMG_PATH"
fi

echo "==> Done"
shasum -a 256 "$DMG_PATH"
ls -lh "$DMG_PATH"
