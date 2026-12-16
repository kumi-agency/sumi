#!/usr/bin/env bash
# Builds libsumi_ffi.so for the Android ABIs and the Kotlin bindings.
#
# Requires the Android NDK (ANDROID_NDK_HOME), cargo-ndk
# (`cargo install cargo-ndk`) and these Rust targets:
#   rustup target add aarch64-linux-android armv7-linux-androideabi \
#                     x86_64-linux-android i686-linux-android
#
# Output (in build/android):
#   jniLibs/<abi>/libsumi_ffi.so
#   kotlin/agency/kumi/sumi/ffi/sumi_ffi.kt
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
out="$root/build/android"
min_api=26

rm -rf "$out"
cargo ndk \
  -t arm64-v8a -t armeabi-v7a -t x86_64 -t x86 \
  --platform "$min_api" \
  -o "$out/jniLibs" \
  build --release -p sumi-ffi

"$root/scripts/generate-bindings.sh" "$out/generated"
mkdir -p "$out/kotlin"
cp -R "$out/generated/agency" "$out/kotlin/"
echo "Built $out"
