#!/usr/bin/env bash
# Builds SumiFFIC.xcframework (static libraries + C headers) for iOS, the
# iOS simulator and macOS, and refreshes the generated Swift bindings in
# apple/Sources/SumiFFI. The root Package.swift uses the XCFramework as its
# binary target.
#
# Requires macOS with Xcode and these Rust targets:
#   rustup target add aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios \
#                     aarch64-apple-darwin x86_64-apple-darwin
#
# Output:
#   build/apple/SumiFFIC.xcframework       binary target for SwiftPM
#   build/apple/SumiFFIC.xcframework.zip   archive for GitHub Releases, with its checksum
#   apple/Sources/SumiFFI/SumiFFI.swift    generated Swift API (checked in)
#
# SUMI_CARGO_ARGS adds cargo arguments, for example to keep syntax
# highlighting for some languages only:
#   SUMI_CARGO_ARGS="--no-default-features --features sumi-highlight/swift" scripts/build-xcframework.sh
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
  cargo build --release -p sumi-ffi --target "$t" ${SUMI_CARGO_ARGS:-}
done

rm -rf "$out"
mkdir -p "$out/headers" "$out/ios-sim" "$out/macos"

# Swift glue, C header and module map from the host build.
cargo build --release -p sumi-ffi
cargo run -p sumi-ffi --features bindgen --bin uniffi-bindgen -- \
  generate --library target/release/libsumi_ffi.dylib \
  --config crates/sumi-ffi/uniffi.toml \
  --language swift --no-format --out-dir "$out/generated"
cp "$out/generated/SumiFFI.swift" "$root/apple/Sources/SumiFFI/SumiFFI.swift"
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
  -output "$out/SumiFFIC.xcframework"

(cd "$out" && zip -qry SumiFFIC.xcframework.zip SumiFFIC.xcframework)
swift package compute-checksum "$out/SumiFFIC.xcframework.zip" > "$out/SumiFFIC.xcframework.zip.sha256"
echo "Built $out/SumiFFIC.xcframework"
