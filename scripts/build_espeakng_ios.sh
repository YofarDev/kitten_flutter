#!/usr/bin/env bash
# Builds the vendored espeak-ng 1.52.0 as a static XCFramework for iOS:
# device arm64 + simulator (arm64 + x86_64).
#
#   scripts/build_espeakng_ios.sh
#
# Output: ios/Frameworks/espeak-ng.xcframework (vendored by the podspec).
# Each slice is one static archive holding libespeak-ng and the ucd helper
# lib (merged with libtool). The plugin resolves the symbols at runtime with
# DynamicLibrary.process(), so the podspec force-loads the archive.
#
# Requires: cmake and Xcode. Overridable via env: IOS_DEPLOYMENT_TARGET
# (default 16.0, what flutter_onnxruntime needs).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="$ROOT/build/espeakng-ios"
OUT="$ROOT/ios/Frameworks"
TARGET="${IOS_DEPLOYMENT_TARGET:-16.0}"

command -v cmake >/dev/null || { echo "cmake not found (brew install cmake)" >&2; exit 1; }
[ -f "$ROOT/third_party/espeak-ng/src/libespeak-ng/speech.c" ] \
  || { echo "vendored espeak-ng source missing" >&2; exit 1; }

rm -rf "$BUILD"
mkdir -p "$BUILD"

# build_slice <name> <sysroot> <archs>  -> $BUILD/<name>/libespeak-ng.a
build_slice() {
  local name="$1" sysroot="$2" archs="$3" dir="$BUILD/$1"
  cmake -S "$ROOT/third_party/espeak-ng-build" -B "$dir" \
    -DCMAKE_SYSTEM_NAME=iOS \
    -DCMAKE_OSX_SYSROOT="$sysroot" \
    -DCMAKE_OSX_ARCHITECTURES="$archs" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$TARGET" \
    -DCMAKE_BUILD_TYPE=Release \
    -DBUILD_SHARED_LIBS=OFF \
    -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY >/dev/null
  cmake --build "$dir" --config Release -j "$(sysctl -n hw.ncpu)" >/dev/null
  # one archive with both espeak-ng and ucd
  xcrun libtool -static -o "$dir/libespeak-ng-all.a" \
    "$dir/libespeak-ng.a" "$dir/libucd.a"
}

build_slice device iphoneos "arm64"
build_slice simulator iphonesimulator "arm64;x86_64"

rm -rf "$OUT/espeak-ng.xcframework"
mkdir -p "$OUT"
xcodebuild -create-xcframework \
  -library "$BUILD/device/libespeak-ng-all.a" \
  -library "$BUILD/simulator/libespeak-ng-all.a" \
  -output "$OUT/espeak-ng.xcframework"

echo "Built $OUT/espeak-ng.xcframework"
for a in "$OUT"/espeak-ng.xcframework/*/*.a; do
  echo "== $a"; lipo -info "$a"
done
du -sh "$OUT/espeak-ng.xcframework"
