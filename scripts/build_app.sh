#!/bin/zsh
set -euo pipefail

SCRIPT_DIR="${0:A:h}"
PROJECT_DIR="${SCRIPT_DIR:h}"
DIST_DIR="$PROJECT_DIR/dist"
APP_DIR="$DIST_DIR/MediaDock 9.app"
cd "$PROJECT_DIR"
mkdir -p "$PROJECT_DIR/.build" "$DIST_DIR"
# A reviewed artifact is never removed or replaced by an ordinary rebuild.
if [[ -e "$APP_DIR" || -L "$APP_DIR" ]]; then
  print -u2 "A previous MediaDock 9.app already exists in dist. Preserve it and build in a fresh checkout, or move that generated artifact to a reviewed archive first."
  exit 1
fi
BUILD_DIR=$(mktemp -d "$PROJECT_DIR/.build/packaging.XXXXXXXX")
STAGE_DIR=$(mktemp -d "$DIST_DIR/.packaging.XXXXXXXX")
cleanup() {
  rm -rf -- "$BUILD_DIR" "$STAGE_DIR"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir -p "$BUILD_DIR/module-cache"

build_with_sdk() {
  local sdk_path="$1"
  local scratch="$2"
  SDKROOT="$sdk_path" \
  CLANG_MODULE_CACHE_PATH="$BUILD_DIR/module-cache" \
  SWIFTPM_MODULECACHE_OVERRIDE="$BUILD_DIR/module-cache" \
    swift build -c release --disable-sandbox --scratch-path "$scratch"
}
bin_path_for_sdk() {
  SDKROOT="$1" swift build -c release --disable-sandbox --scratch-path "$2" --show-bin-path
}
DEFAULT_SDK="$(xcrun --sdk macosx --show-sdk-path)"
SDK="$DEFAULT_SDK"
SCRATCH="$BUILD_DIR/primary"
if ! build_with_sdk "$SDK" "$SCRATCH"; then
  FALLBACK_SDK="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
  if [[ ! -d "$FALLBACK_SDK" || "$DEFAULT_SDK" == "$FALLBACK_SDK" ]]; then
    print -u2 "The build failed. No package published."
    exit 1
  fi
  # Different SDK, entirely fresh scratch tree: a failed first build can never
  # supply the binary for the successful fallback.
  SDK="$FALLBACK_SDK"
  SCRATCH="$BUILD_DIR/fallback"
  print -u2 "Retrying with the installed compatibility SDK in a fresh build directory."
  build_with_sdk "$SDK" "$SCRATCH"
fi
BIN_DIR="$(bin_path_for_sdk "$SDK" "$SCRATCH")"
PRODUCT="$BIN_DIR/MediaDock9"
if [[ ! -x "$PRODUCT" || -L "$PRODUCT" || "${PRODUCT:A}" != "${SCRATCH:A}/"* ]]; then
  print -u2 "No fresh executable in the successful build's scratch tree."
  exit 1
fi

STAGED_APP="$STAGE_DIR/MediaDock 9.app"
mkdir -p "$STAGED_APP/Contents/MacOS" "$STAGED_APP/Contents/Resources"
cp "$PRODUCT" "$STAGED_APP/Contents/MacOS/MediaDock9"
strip -x "$STAGED_APP/Contents/MacOS/MediaDock9"
cp "$PROJECT_DIR/Info.plist" "$STAGED_APP/Contents/Info.plist"
cp "$PROJECT_DIR/Resources/AppIcon-1024.png" "$STAGED_APP/Contents/Resources/AppIcon-1024.png"
cp "$PROJECT_DIR/Resources/benign-monster-octopus.png" "$STAGED_APP/Contents/Resources/benign-monster-octopus.png"
codesign --force --deep --sign - "$STAGED_APP"
codesign --verify --deep --strict "$STAGED_APP"
# Run the app's offline self-test only against the staged executable.
"$STAGED_APP/Contents/MacOS/MediaDock9" --self-test

# Darwin's atomic no-replace rename cannot overwrite a concurrently published
# directory (including an empty directory or symlink). No deletion of old apps.
python3 - "$STAGED_APP" "$APP_DIR" <<'PY'
import ctypes, errno, os, sys
lib = ctypes.CDLL(None, use_errno=True)
rename = lib.renamex_np
rename.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint]
rename.restype = ctypes.c_int
RENAME_EXCL = 0x00000004
if rename(os.fsencode(sys.argv[1]), os.fsencode(sys.argv[2]), RENAME_EXCL):
    err = ctypes.get_errno()
    raise OSError(err, os.strerror(err), sys.argv[2])
PY
print "$APP_DIR"
