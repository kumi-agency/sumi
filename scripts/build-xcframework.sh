#!/usr/bin/env bash
# Builds SumiCore.xcframework (static libraries + C headers) and the Swift
# bindings for iOS, the iOS simulator and macOS.
#
# Requires macOS with Xcode and these Rust targets:
#   rustup target add aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios \
#                     aarch64-apple-darwin x86_64-apple-darwin
#
# Output (in build/apple):
#   SumiCore.xcframework       binary target for SwiftPM
#   SumiCore.xcframework.zip   archive for GitHub Releases, with its checksum
#   Sources/SumiFFI.swift      generated Swift API
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
out="$root/build/apple"
lib="libsumi_ffi.a"

targets=(aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios aarch64-apple-darwin x86_64-apple-darwin)
export IPHONEOS_DEPLOYMENT_TARGET=16.0
export MACOSX_DEPLOYMENT_TARGET=13.0

for t in "${targets[@]}"; do
  cargo build --release -p sumi-ffi --target "$t"
done

rm -rf "$out"
mkdir -p "$out/headers" "$out/Sources" "$out/ios-sim" "$out/macos"

# Swift glue, C header and module map from the host build.
cargo build --release -p sumi-ffi
cargo run -p sumi-ffi --features bindgen --bin uniffi-bindgen -- \
  generate --library target/release/libsumi_ffi.dylib \
  --config crates/sumi-ffi/uniffi.toml \
  --language swift --no-format --out-dir "$out/generated"
cp "$out/generated/SumiFFI.swift" "$out/Sources/"
cp "$out/generated/SumiFFIC.h" "$out/headers/"
cp "$out/generated/SumiFFIC.modulemap" "$out/headers/module.modulemap"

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
  -output "$out/SumiCore.xcframework"

(cd "$out" && zip -qry SumiCore.xcframework.zip SumiCore.xcframework)
swift package compute-checksum "$out/SumiCore.xcframework.zip" > "$out/SumiCore.xcframework.zip.sha256"
echo "Built $out/SumiCore.xcframework"
