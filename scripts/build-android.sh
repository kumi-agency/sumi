#!/usr/bin/env bash
# Builds libsumi_ffi.so for the Android ABIs, with the JNI exports that the
# hand-written Kotlin bindings in android/sumi-compose call, and without
# the C exports that Apple uses.
#
# Requires the Android NDK (ANDROID_NDK_HOME), cargo-ndk
# (`cargo install cargo-ndk`) and these Rust targets:
#   rustup target add aarch64-linux-android armv7-linux-androideabi \
#                     x86_64-linux-android i686-linux-android
#
# Output (in build/android):
#   jniLibs/<abi>/libsumi_ffi.so, picked up by android/sumi-compose
#
# SUMI_CARGO_ARGS replaces the default `--features highlight,math,diagrams`, for
# example to keep syntax highlighting for some languages only, or to leave
# out math layout:
#   SUMI_CARGO_ARGS="--no-default-features --features sumi-highlight/kotlin,math" scripts/build-android.sh
# (`--no-default-features` is always passed, so it may be left out.)
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
out="$root/build/android"
min_api=26

args="${SUMI_CARGO_ARGS---features highlight,math,diagrams}"
args="${args//--no-default-features/}"

rm -rf "$out"
# Strip the symbol table as well as debug info; the exported JNI functions
# stay in the dynamic symbol table, which is all System.loadLibrary needs.
# shellcheck disable=SC2086 # word splitting is intended
CARGO_PROFILE_RELEASE_STRIP=symbols cargo ndk \
  -t arm64-v8a -t armeabi-v7a -t x86_64 -t x86 \
  --platform "$min_api" \
  -o "$out/jniLibs" \
  build --release -p sumi-ffi --no-default-features --features jni $args
echo "Built $out"
