#!/bin/bash
# Builds Retinize.app for Apple Silicon (macOS 27+) using only the
# Xcode Command Line Tools — full Xcode is NOT required.
#
#   Install the tools once:  xcode-select --install
#   Build:                   ./build.sh
#   Run the tests first:     ./build.sh --test
#   Build and install:       ./build.sh --install   (replaces /Applications/Retinize.app)
#
# Result: build/Retinize.app and build/Retinize-<version>.zip
#
# CFBundleVersion (the build number) is stamped at build time as yyyyMMddHHmm in UTC.
# Override with BUILD_NUMBER=... ./build.sh. WERROR=1 treats compiler warnings as errors (CI).

set -euo pipefail
cd "$(dirname "$0")"

NAME=Retinize
SRC=Retinize
BUILD=build
APP="$BUILD/$NAME.app"
PLIST="$SRC/Info.plist"
DEST="/Applications/$NAME.app"
PB=/usr/libexec/PlistBuddy

INSTALL=0
TEST=0
for arg in "$@"; do
  case "$arg" in
    --install) INSTALL=1 ;;
    --test) TEST=1 ;;
    -h|--help) sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "error: unknown option $arg (see ./build.sh --help)" >&2; exit 1 ;;
  esac
done

# --- Checks -----------------------------------------------------------------

if ! xcrun --sdk macosx --find swiftc >/dev/null 2>&1; then
  echo "error: Swift compiler not found. Install Command Line Tools: xcode-select --install" >&2
  exit 1
fi

VERSION=$("$PB" -c 'Print :CFBundleShortVersionString' "$PLIST")
BUILD_NUMBER=${BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}
MIN_MACOS=$("$PB" -c 'Print :LSMinimumSystemVersion' "$PLIST")
SDK_VERSION=$(xcrun --sdk macosx --show-sdk-version)

if (( ${SDK_VERSION%%.*} < ${MIN_MACOS%%.*} )); then
  echo "error: macOS SDK $SDK_VERSION is older than $MIN_MACOS." >&2
  echo "       Update Command Line Tools in System Settings → General → Software Update." >&2
  exit 1
fi

SWIFTC=(xcrun --sdk macosx swiftc -swift-version 6 -target "arm64-apple-macos$MIN_MACOS")
if [[ "${WERROR:-0}" == 1 ]]; then SWIFTC+=(-warnings-as-errors); fi

rm -rf "$BUILD"
mkdir -p "$BUILD"

# --- Tests ------------------------------------------------------------------

if (( TEST )); then
  echo "Testing $NAME"
  "${SWIFTC[@]}" -module-name RetinizeTests -o "$BUILD/tests" "$SRC"/Core/*.swift Tests/*.swift
  "$BUILD/tests"
fi

echo "Building $NAME $VERSION ($BUILD_NUMBER) (arm64, macOS $MIN_MACOS+, SDK $SDK_VERSION)"

# --- Compile ----------------------------------------------------------------

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

"${SWIFTC[@]}" \
  -O -whole-module-optimization \
  -module-name "$NAME" \
  -o "$APP/Contents/MacOS/$NAME" \
  -import-objc-header "$SRC/PrivateAPI.h" \
  "$SRC"/*.swift "$SRC"/Core/*.swift
strip -x "$APP/Contents/MacOS/$NAME"

# --- Icon -------------------------------------------------------------------

ICON="$SRC/Resources/AppIcon.icns"
if [[ ! -f "$ICON" ]]; then
  echo "Rendering the app icon"
  xcrun --sdk macosx swiftc -O -o "$BUILD/make_icon" "$SRC/Tools/make_icon.swift"
  "$BUILD/make_icon" "$BUILD/AppIcon.iconset"
  iconutil -c icns "$BUILD/AppIcon.iconset" -o "$BUILD/AppIcon.icns"
  ICON="$BUILD/AppIcon.icns"
fi

# --- Bundle -----------------------------------------------------------------

cp "$PLIST" "$APP/Contents/Info.plist"
"$PB" -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"
cp "$ICON" "$APP/Contents/Resources/AppIcon.icns"
plutil -lint -s "$APP/Contents/Info.plist"

# --- Sign (ad-hoc, hardened runtime) ----------------------------------------

codesign --force --sign - --options runtime --timestamp=none "$APP"
codesign --verify --strict "$APP"

# --- Package ----------------------------------------------------------------

ditto -c -k --keepParent "$APP" "$BUILD/$NAME-$VERSION.zip"

echo "Architecture: $(lipo -archs "$APP/Contents/MacOS/$NAME")"
echo "Done: $APP ($(du -sh "$APP" | cut -f1))"
echo "      $BUILD/$NAME-$VERSION.zip"

# --- Install (optional) -----------------------------------------------------

if (( INSTALL )); then
  rm -rf "$DEST"
  ditto "$APP" "$DEST"
  echo "Installed: $DEST"
  echo "Run: open $DEST (quit the running copy first)"
fi
