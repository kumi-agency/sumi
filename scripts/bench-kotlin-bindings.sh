#!/usr/bin/env bash
# Measures the cost of streaming through the hand-written JNI bindings on the
# JVM: runs bindings-tests/kotlin/Bench.kt against a host build of
# libsumi_ffi built like the Android one. Prints a Markdown table (also
# appended to the GitHub job summary).
#
# The numbers come from the host JVM (HotSpot), not from ART on a device, so
# compare them only with other runs of this script on the same machine.
#
# Needs a JDK (17+). Set KOTLINC to use a local compiler; otherwise a pinned
# release is downloaded into build/tools and checked by SHA-256.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
tools="$root/build/tools"
out="$root/build/bench"
mkdir -p "$tools"
rm -rf "$out"
mkdir -p "$out"

kotlin_version="2.1.0"
kotlin_sha256="b6698d5728ad8f9edcdd01617d638073191d8a03139cc538a391b4e3759ad297"

fetch() { # url dest sha256
  if [ ! -f "$2" ]; then
    curl -fsSL --retry 4 --retry-delay 3 --retry-all-errors -o "$2.part" "$1"
    echo "$3  $2.part" | sha256sum -c - >/dev/null
    mv "$2.part" "$2"
  fi
}

if [ -z "${KOTLINC:-}" ]; then
  fetch "https://github.com/JetBrains/kotlin/releases/download/v$kotlin_version/kotlin-compiler-$kotlin_version.zip" \
    "$tools/kotlin-compiler.zip" "$kotlin_sha256"
  [ -d "$tools/kotlinc" ] || unzip -q "$tools/kotlin-compiler.zip" -d "$tools"
  KOTLINC="$tools/kotlinc/bin/kotlinc"
fi
stdlib="$(dirname "$KOTLINC")/../lib/kotlin-stdlib.jar"

target="$root/target/jni"
cargo build --release -p sumi-ffi --no-default-features --features jni,highlight,math,diagrams \
  --target-dir "$target"

bench="$root/bindings-tests/kotlin/Bench.kt"
"$KOTLINC" -nowarn "$root"/android/sumi-compose/src/main/kotlin/agency/kumi/sumi/ffi/*.kt "$bench" \
  -d "$out/jni.jar"

fixtures="$root/crates/sumi-core/tests/fixtures"
java -Djava.library.path="$target/release" -cp "$out/jni.jar:$stdlib" BenchKt "$fixtures" >"$out/jni.tsv"

{
  echo "### Kotlin bindings (JNI) on the host JVM, microseconds"
  echo
  echo "| Case | JNI + flat format |"
  echo "| :--- | ---: |"
  awk -F '\t' '{ printf "| %s | %s |\n", $1, $2 }' "$out/jni.tsv"
  echo
  ffi_bytes() { unzip -l "$1" | awk '$4 ~ /^agency\/kumi\/sumi\/ffi\// { n += $1 } END { print n }'; }
  echo "Compiled binding classes (package agency.kumi.sumi.ffi, uncompressed, before R8): $(ffi_bytes "$out/jni.jar") bytes."
  echo
  echo "Streaming rows are per push, with SumiStreamState's options; the last row is per parse."
  echo "$(java -version 2>&1 | grep -v "^Picked up" | head -1), $(uname -m)."
} | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
