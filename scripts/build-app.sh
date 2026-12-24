#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="Debug"
MAKE_DMG=false

for arg in "$@"; do
  case "$arg" in
    Debug|Release)
      CONFIG="$arg"
      ;;
    --dmg)
      MAKE_DMG=true
      ;;
    -h|--help)
      echo "Usage: ./scripts/build-app.sh [Debug|Release] [--dmg]"
      exit 0
      ;;
    *)
      echo "Unknown argument: $arg" >&2
      echo "Usage: ./scripts/build-app.sh [Debug|Release] [--dmg]" >&2
      exit 1
      ;;
  esac
done

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "error: xcodegen is required. Install with: brew install xcodegen" >&2
  exit 1
fi

DERIVED="$ROOT_DIR/.build/DerivedData"
OUT_APP="$ROOT_DIR/.build/Parity.app"

cd "$ROOT_DIR"

echo "→ Generating Parity.xcodeproj via xcodegen..."
xcodegen generate

echo "→ Building headless 'parity' CLI (release)..."
swift build -c release --product parity

echo "→ Building Parity.app ($CONFIG)..."
xcodebuild \
  -project "$ROOT_DIR/Parity.xcodeproj" \
  -scheme Parity \
  -configuration "$CONFIG" \
  -derivedDataPath "$DERIVED" \
  OBJROOT="$DERIVED/Build/Intermediates.noindex" \
  SYMROOT="$DERIVED/Build/Products" \
  CONFIGURATION_BUILD_DIR="$DERIVED/Build/Products/$CONFIG" \
  build

BUILT_APP="$DERIVED/Build/Products/$CONFIG/Parity.app"
SIGN_STAGE="$(mktemp -d /tmp/parity-sign-XXXXXX)"
cleanup_stage() {
  rm -rf "$SIGN_STAGE"
}
trap cleanup_stage EXIT
STAGED_APP="$SIGN_STAGE/Parity.app"
ditto --norsrc "$BUILT_APP" "$STAGED_APP"

CLI_BIN="$ROOT_DIR/.build/release/parity"
ENTITLEMENTS="$ROOT_DIR/Sources/ParityApp/Parity.entitlements"
if [ -x "$CLI_BIN" ]; then
  echo "→ Bundling 'parity' CLI into Parity.app/Contents/Resources/parity..."
  cp "$CLI_BIN" "$STAGED_APP/Contents/Resources/parity"
  chmod +x "$STAGED_APP/Contents/Resources/parity"
fi
# Strip Finder/iCloud extended attributes in a local non-FileProvider stage before codesigning.
xattr -cr "$STAGED_APP" 2>/dev/null || true
if [ -x "$STAGED_APP/Contents/Resources/parity" ]; then
  codesign --force --sign - --timestamp=none "$STAGED_APP/Contents/Resources/parity"
fi
if [ -d "$STAGED_APP/Contents/Frameworks/ParityCore.framework" ]; then
  codesign --force --sign - --timestamp=none "$STAGED_APP/Contents/Frameworks/ParityCore.framework"
fi
codesign --force --sign - --entitlements "$ENTITLEMENTS" --timestamp=none "$STAGED_APP"
codesign --verify --deep --strict "$STAGED_APP"

rm -rf "$OUT_APP"
ditto --norsrc "$STAGED_APP" "$OUT_APP"

echo "✓ Built: $OUT_APP"

if [ "$MAKE_DMG" = true ]; then
  DMG_STAGE="$SIGN_STAGE/dmg-stage"
  OUT_DMG="$ROOT_DIR/.build/Parity-$CONFIG.dmg"
  rm -rf "$DMG_STAGE" "$OUT_DMG"
  mkdir -p "$DMG_STAGE"
  ditto --norsrc "$STAGED_APP" "$DMG_STAGE/Parity.app"
  ln -s /Applications "$DMG_STAGE/Applications"
  hdiutil create -volname "Parity" -srcfolder "$DMG_STAGE" -ov -format UDZO "$OUT_DMG" >/dev/null
  echo "✓ Packaged DMG: $OUT_DMG"
fi
