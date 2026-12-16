#!/usr/bin/env bash
# Builds libsumi_ffi.so for the Android ABIs and the Kotlin bindings.
#
# Requires the Android NDK (ANDROID_NDK_HOME), cargo-ndk
# (`cargo install cargo-ndk`) and these Rust targets:
#   rustup target add aarch64-linux-android armv7-linux-androideabi \
#                     x86_64-linux-android i686-linux-android
#
# Output (in build/android):
#   jniLibs/<abi>/libsumi_ffi.so, picked up by android/sumi-compose
#   kotlin/agency/kumi/sumi/ffi/sumi_ffi.kt
# The Kotlin bindings are also copied into android/sumi-compose, where they
# are checked in.
#
# SUMI_CARGO_ARGS adds cargo arguments, for example to keep syntax
# highlighting for some languages only:
#   SUMI_CARGO_ARGS="--no-default-features --features sumi-highlight/kotlin" scripts/build-android.sh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
out="$root/build/android"
min_api=26

rm -rf "$out"
# Strip the symbol table as well as debug info; the exported FFI functions
# stay in the dynamic symbol table, which is all JNA needs.
CARGO_PROFILE_RELEASE_STRIP=symbols cargo ndk \
  -t arm64-v8a -t armeabi-v7a -t x86_64 -t x86 \
  --platform "$min_api" \
  -o "$out/jniLibs" \
  build --release -p sumi-ffi ${SUMI_CARGO_ARGS:-} # word splitting is intended

"$root/scripts/generate-bindings.sh" "$out/generated"
mkdir -p "$out/kotlin"
cp -R "$out/generated/agency" "$out/kotlin/"
cp "$out/kotlin/agency/kumi/sumi/ffi/sumi_ffi.kt" \
  "$root/android/sumi-compose/src/main/kotlin/agency/kumi/sumi/ffi/sumi_ffi.kt"
echo "Built $out"
