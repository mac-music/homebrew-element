#!/usr/bin/env bash
#
# Build a macOS disk image of Kushview Element from upstream sources.
#
# Usage: scripts/build-macos.sh <version> [output-dir]
#
# <version> is an upstream git tag (https://github.com/kushview/element).
# The disk image is written to <output-dir>/Element-<version>-macOS.dmg.
# When GITHUB_OUTPUT is set, dmg-name, artifact-name and sha256 are appended
# as step outputs for the GitHub Actions workflows.

set -euo pipefail

if [[ $# -lt 1 || $# -gt 2 ]]; then
  echo "usage: $0 <version> [output-dir]" >&2
  exit 1
fi

VERSION="$1"
OUT_DIR="${2:-dist}"
UPSTREAM_REPO="${ELEMENT_UPSTREAM_REPO:-https://github.com/kushview/element.git}"
APP_NAME="Element.app"
DMG_NAME="Element-${VERSION}-macOS.dmg"
ARTIFACT_NAME="Element-${VERSION}-macOS"
OSX_ARCHS="${ELEMENT_OSX_ARCHS:-arm64;x86_64}"
OSX_DEPLOYMENT_TARGET="${ELEMENT_OSX_DEPLOYMENT_TARGET:-11.0}"

WORK_DIR="${ELEMENT_WORK_DIR:-$(mktemp -d "${TMPDIR:-/tmp}/element-build.XXXXXX")}"
SRC_DIR="$WORK_DIR/src"
BUILD_DIR="$WORK_DIR/build"
STAGE_DIR="$WORK_DIR/stage"
DMG_STAGE_DIR="$WORK_DIR/dmg"

log() { echo "==> $*"; }
die() { echo "error: $*" >&2; exit 1; }

log "Fetching kushview/element ${VERSION}"
git clone --depth 1 --branch "$VERSION" \
  --recurse-submodules --shallow-submodules \
  "$UPSTREAM_REPO" "$SRC_DIR"

if [[ -f "$SRC_DIR/CMakeLists.txt" ]]; then
  log "Configuring CMake (archs: ${OSX_ARCHS}, deployment target: ${OSX_DEPLOYMENT_TARGET})"
  # ELEMENT_ENABLE_UPDATER=OFF: updates are handled by Homebrew, not Sparkle.
  # ELEMENT_BUILD_PLUGINS=OFF: this tap ships the standalone application only.
  cmake -S "$SRC_DIR" -B "$BUILD_DIR" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_OSX_ARCHITECTURES="$OSX_ARCHS" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$OSX_DEPLOYMENT_TARGET" \
    -DELEMENT_ENABLE_UPDATER=OFF \
    -DELEMENT_BUILD_PLUGINS=OFF \
    -DELEMENT_BUILD_TESTS=OFF

  log "Building"
  cmake --build "$BUILD_DIR" --config Release --parallel

  log "Installing app bundle"
  cmake --install "$BUILD_DIR" --prefix "$STAGE_DIR"
elif [[ -f "$SRC_DIR/meson.build" ]]; then
  die "Element ${VERSION} is built with Meson, which this script does not support yet."
elif [[ -f "$SRC_DIR/wscript" ]]; then
  die "Element ${VERSION} is built with Waf, which this script does not support yet."
else
  die "Element ${VERSION}: unrecognized build system."
fi

APP_PATH="$STAGE_DIR/Applications/$APP_NAME"
[[ -d "$APP_PATH" ]] || die "$APP_NAME not found in $STAGE_DIR/Applications"

EXECUTABLE_NAME=$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" "$APP_PATH/Contents/Info.plist")
EXECUTABLE_PATH="$APP_PATH/Contents/MacOS/$EXECUTABLE_NAME"
[[ -f "$EXECUTABLE_PATH" ]] || die "Executable not found: $EXECUTABLE_PATH"

log "Architectures: $(lipo -archs "$EXECUTABLE_PATH")"

log "Signing (ad-hoc)"
codesign --force --deep --sign - "$APP_PATH"
codesign --verify --deep --strict "$APP_PATH"

log "Creating $DMG_NAME"
mkdir -p "$OUT_DIR" "$DMG_STAGE_DIR"
rm -f "$OUT_DIR/$DMG_NAME"
cp -R "$APP_PATH" "$DMG_STAGE_DIR/"
ln -s /Applications "$DMG_STAGE_DIR/Applications"
hdiutil create \
  -volname "Element ${VERSION}" \
  -srcfolder "$DMG_STAGE_DIR" \
  -ov -format UDZO \
  "$OUT_DIR/$DMG_NAME" >/dev/null

SHA256=$(shasum -a 256 "$OUT_DIR/$DMG_NAME" | awk '{print $1}')

log "Disk image: $OUT_DIR/$DMG_NAME"
log "SHA-256:    $SHA256"

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  {
    echo "dmg-name=${DMG_NAME}"
    echo "artifact-name=${ARTIFACT_NAME}"
    echo "sha256=${SHA256}"
  } >> "$GITHUB_OUTPUT"
fi
