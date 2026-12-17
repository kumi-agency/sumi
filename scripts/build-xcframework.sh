#!/usr/bin/env bash
# Builds SumiFFIC.xcframework (static libraries + the C header and module
# map in crates/sumi-ffi/include) for iOS, the iOS simulator and macOS. The
# root Package.swift uses the XCFramework as its binary target; the Swift
# bindings over it are hand-written, in apple/Sources/SumiFFI.
#
# Requires macOS with Xcode and these Rust targets:
#   rustup target add aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios \
#                     aarch64-apple-darwin x86_64-apple-darwin
#
# Output:
#   build/apple/SumiFFIC.xcframework       binary target for SwiftPM
#   build/apple/SumiFFIC.xcframework.zip   archive for GitHub Releases, with its checksum
#
# SUMI_CARGO_ARGS adds cargo arguments, for example to keep syntax
# highlighting for some languages only:
#   SUMI_CARGO_ARGS="--no-default-features --features sumi-highlight/swift" scripts/build-xcframework.sh
# (The C exports, the `capi` feature, are always built.)
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
out="$root/build/apple"
lib="libsumi_ffi.a"

targets=(aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios aarch64-apple-darwin x86_64-apple-darwin)
export IPHONEOS_DEPLOYMENT_TARGET=16.0
export MACOSX_DEPLOYMENT_TARGET=13.0

for t in "${targets[@]}"; do
  # shellcheck disable=SC2086 # word splitting is intended
  cargo build --release -p sumi-ffi --target "$t" --features capi ${SUMI_CARGO_ARGS:-}
done

rm -rf "$out"
mkdir -p "$out/headers" "$out/ios-sim" "$out/macos"
cp crates/sumi-ffi/include/sumi_ffi.h crates/sumi-ffi/include/module.modulemap "$out/headers/"

lipo -create \
  "target/aarch64-apple-ios-sim/release/$lib" \
  "target/x86_64-apple-ios/release/$lib" \
  -output "$out/ios-sim/$lib"
lipo -create \
  "target/aarch64-apple-darwin/release/$lib" \
  "target/x86_64-apple-darwin/release/$lib" \
  -output "$out/macos/$lib"

xcodebuild -create-xcframework \
  -library "target/aarch64-apple-ios/release/$lib" -headers "$out/headers" \
  -library "$out/ios-sim/$lib" -headers "$out/headers" \
  -library "$out/macos/$lib" -headers "$out/headers" \
  -output "$out/SumiFFIC.xcframework"

(cd "$out" && zip -qry SumiFFIC.xcframework.zip SumiFFIC.xcframework)
swift package compute-checksum "$out/SumiFFIC.xcframework.zip" > "$out/SumiFFIC.xcframework.zip.sha256"
echo "Built $out/SumiFFIC.xcframework"
