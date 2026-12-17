#!/usr/bin/env bash
# Builds sumi-ffi for the host and generates the UniFFI bindings: Swift, which
# the Apple packages use (checked in as apple/Sources/SumiFFI/SumiFFI.swift),
# and Kotlin, which nothing in the repository uses any more (Android has
# hand-written JNI bindings, and scripts/bench-kotlin-bindings.sh generates
# its own copy as the JNA baseline).
#
# Usage: scripts/generate-bindings.sh [out-dir]   (default: build/bindings)
# Runs on Linux and macOS; no Apple or Android toolchain is needed.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
out="${1:-$root/build/bindings}"
cd "$root"

cargo build --release -p sumi-ffi

case "$(uname -s)" in
  Darwin) lib="target/release/libsumi_ffi.dylib" ;;
  *) lib="target/release/libsumi_ffi.so" ;;
esac

rm -rf "$out"
cargo run -p sumi-ffi --features bindgen --bin uniffi-bindgen -- \
  generate --library "$lib" \
  --config crates/sumi-ffi/uniffi.toml \
  --language kotlin --language swift \
  --no-format \
  --out-dir "$out"

echo "Bindings written to $out"
