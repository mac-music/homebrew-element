#!/usr/bin/env bash
#
# Build a macOS archive of Kushview Element from upstream sources.
#
# Usage: scripts/build-macos.sh <version> [output-dir]
#
# <version> is an upstream git tag (https://github.com/kushview/element).
# The archive is written to <output-dir>/element-<version>-macos-universal.zip.
#
# Builds are reproducible: the build directory is fixed (so absolute source
# paths embedded in the binary are stable), compiler date/time macros are
# pinned to the upstream tag's commit date, and the archive metadata is
# normalized. Rebuilding the same version on the same runner image therefore
# produces an identical SHA-256 checksum.
#
# When GITHUB_OUTPUT is set, archive-name, artifact-name and sha256 are
# appended as step outputs for the GitHub Actions workflows.

set -euo pipefail

if [[ $# -lt 1 || $# -gt 2 ]]; then
  echo "usage: $0 <version> [output-dir]" >&2
  exit 1
fi

VERSION="$1"
OUT_DIR="${2:-dist}"
UPSTREAM_REPO="${ELEMENT_UPSTREAM_REPO:-https://github.com/kushview/element.git}"
APP_NAME="Element.app"
ARCHIVE_NAME="element-${VERSION}-macos-universal.zip"
ARTIFACT_NAME="element-${VERSION}-macos-universal"
OSX_ARCHS="${ELEMENT_OSX_ARCHS:-arm64;x86_64}"
OSX_DEPLOYMENT_TARGET="${ELEMENT_OSX_DEPLOYMENT_TARGET:-11.0}"

# Keep the build directory fixed: the absolute source path ends up in the
# binary (e.g. in template type names), so it must not change between builds.
WORK_DIR="${ELEMENT_WORK_DIR:-$PWD/.build/element}"
SRC_DIR="$WORK_DIR/src"
BUILD_DIR="$WORK_DIR/build"
STAGE_DIR="$WORK_DIR/stage"

log() { echo "==> $*"; }
die() { echo "error: $*" >&2; exit 1; }

rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"

log "Fetching kushview/element ${VERSION}"
git clone --depth 1 --branch "$VERSION" \
  --recurse-submodules --shallow-submodules \
  "$UPSTREAM_REPO" "$SRC_DIR"

# Pin compile-time dates and archive member timestamps for reproducibility.
SOURCE_DATE_EPOCH="$(git -C "$SRC_DIR" log -1 --format=%ct)"
export SOURCE_DATE_EPOCH
export ZERO_AR_DATE=1

if [[ -f "$SRC_DIR/CMakeLists.txt" ]]; then
  log "Configuring CMake (archs: ${OSX_ARCHS}, deployment target: ${OSX_DEPLOYMENT_TARGET})"
  # Locally, Boost headers often live in a shared include directory that may also
  # contain an incompatible system Lua; expose only boost/ to the compiler.
  # On CI, BOOST_ROOT is provided by the workflow and the original path is kept.
  CMAKE_BOOST_ARGS=()
  if [[ -z "${BOOST_ROOT:-}" ]]; then
    for d in /opt/homebrew/include /usr/local/include; do
      if [[ -d "$d/boost" ]]; then
        mkdir -p "$WORK_DIR/boost-include"
        ln -s "$d/boost" "$WORK_DIR/boost-include/boost"
        CMAKE_BOOST_ARGS=(-DBoost_INCLUDE_DIR="$WORK_DIR/boost-include" -DBOOST_INCLUDEDIR="$WORK_DIR/boost-include")
        break
      fi
    done
  fi
  # ELEMENT_ENABLE_UPDATER=OFF: updates are handled by Homebrew, not Sparkle.
  # ELEMENT_BUILD_PLUGINS=OFF: this tap ships the standalone application only.
  cmake -S "$SRC_DIR" -B "$BUILD_DIR" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_OSX_ARCHITECTURES="$OSX_ARCHS" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$OSX_DEPLOYMENT_TARGET" \
    -DELEMENT_ENABLE_UPDATER=OFF \
    -DELEMENT_BUILD_PLUGINS=OFF \
    -DELEMENT_BUILD_TESTS=OFF \
    -DBoost_NO_BOOST_CMAKE=ON \
    ${CMAKE_BOOST_ARGS[@]+"${CMAKE_BOOST_ARGS[@]}"}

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

log "Creating $ARCHIVE_NAME"
mkdir -p "$OUT_DIR"
rm -f "$OUT_DIR/$ARCHIVE_NAME"
python3 - "$APP_PATH" "$OUT_DIR/$ARCHIVE_NAME" <<'PY'
import os
import stat
import sys
import zipfile

app_path = sys.argv[1].rstrip("/")
out_path = sys.argv[2]
root = os.path.dirname(app_path)
fixed_date = (2020, 1, 1, 0, 0, 0)


def zip_info(arcname, mode):
    info = zipfile.ZipInfo(arcname, date_time=fixed_date)
    info.create_system = 3  # Unix
    info.external_attr = mode << 16
    if stat.S_ISDIR(mode):
        info.external_attr |= 0x10
        info.compress_type = zipfile.ZIP_STORED
    else:
        info.compress_type = zipfile.ZIP_DEFLATED
    return info


def entries(rel):
    full = os.path.join(root, rel)
    st = os.lstat(full)
    if stat.S_ISDIR(st.st_mode):
        yield rel + "/", full, stat.S_IFDIR | 0o755
        for name in sorted(os.listdir(full)):
            yield from entries(os.path.join(rel, name))
    elif stat.S_ISLNK(st.st_mode):
        yield rel, full, stat.S_IFLNK | 0o777
    else:
        mode = 0o755 if st.st_mode & 0o111 else 0o644
        yield rel, full, stat.S_IFREG | mode


with zipfile.ZipFile(out_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
    for arcname, full, mode in entries(os.path.basename(app_path)):
        if stat.S_ISDIR(mode):
            data = b""
        elif stat.S_ISLNK(mode):
            data = os.readlink(full).encode()
        else:
            with open(full, "rb") as f:
                data = f.read()
        zf.writestr(zip_info(arcname, mode), data)
PY

SHA256=$(shasum -a 256 "$OUT_DIR/$ARCHIVE_NAME" | awk '{print $1}')

log "Archive: $OUT_DIR/$ARCHIVE_NAME"
log "SHA-256: $SHA256"

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  {
    echo "archive-name=${ARCHIVE_NAME}"
    echo "artifact-name=${ARTIFACT_NAME}"
    echo "sha256=${SHA256}"
  } >> "$GITHUB_OUTPUT"
fi
