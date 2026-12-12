#!/usr/bin/env bash
# Builds the vendored espeak-ng 1.52.0 into a universal (arm64 + x86_64)
# libespeak-ng.dylib for the macOS plugin.
#
#   scripts/build_espeakng_macos.sh
#
# Output: macos/Libraries/libespeak-ng.dylib (vendored by the podspec;
# install name @rpath/libespeak-ng.dylib).
#
# Requires: cmake and Xcode command line tools. Overridable via env:
#   MACOS_DEPLOYMENT_TARGET (default 10.15), ARCHS (default "arm64;x86_64").
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="$ROOT/build/espeakng-macos"
OUT="$ROOT/macos/Libraries"
TARGET="${MACOS_DEPLOYMENT_TARGET:-10.15}"
ARCHS="${ARCHS:-arm64;x86_64}"

command -v cmake >/dev/null || { echo "cmake not found (brew install cmake)" >&2; exit 1; }
[ -f "$ROOT/third_party/espeak-ng/src/libespeak-ng/speech.c" ] \
  || { echo "vendored espeak-ng source missing" >&2; exit 1; }

rm -rf "$BUILD"
cmake -S "$ROOT/third_party/espeak-ng-build" -B "$BUILD" \
  -DCMAKE_BUILD_TYPE=Release \
  -DBUILD_SHARED_LIBS=ON \
  -DCMAKE_OSX_ARCHITECTURES="$ARCHS" \
  -DCMAKE_OSX_DEPLOYMENT_TARGET="$TARGET"
cmake --build "$BUILD" --target espeak-ng --config Release -j "$(sysctl -n hw.ncpu)"

mkdir -p "$OUT"
cp "$BUILD/libespeak-ng.dylib" "$OUT/libespeak-ng.dylib"
strip -x "$OUT/libespeak-ng.dylib"
# strip invalidates the (ad hoc) signature: sign again so dyld accepts it
codesign --force --sign - "$OUT/libespeak-ng.dylib"

# SwiftPM binary targets require an XCFramework; keep it next to the dylib.
rm -rf "$OUT/libespeak-ng.xcframework"
xcodebuild -create-xcframework -library "$OUT/libespeak-ng.dylib" \
  -output "$OUT/libespeak-ng.xcframework"

echo "Built $OUT/libespeak-ng.dylib"
file "$OUT/libespeak-ng.dylib"
otool -L "$OUT/libespeak-ng.dylib"
