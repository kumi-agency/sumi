#!/usr/bin/env bash
# Compares the cost of streaming through the Kotlin bindings on the JVM:
# the hand-written JNI bindings that Android uses now, against the
# UniFFI-generated JNA bindings it used before. Both run the same
# bindings-tests/kotlin/Bench.kt against one host build of libsumi_ffi that
# has both the UniFFI and the JNI exports. Prints a Markdown table (also
# appended to the GitHub job summary).
#
# The numbers come from the host JVM (HotSpot), not from ART on a device, so
# only their ratio is meaningful.
#
# Needs a JDK (17+). Set KOTLINC and JNA_JAR to use local copies; otherwise
# pinned releases are downloaded into build/tools and checked by SHA-256.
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
jna_version="5.14.0"
jna_sha256="34ed1e1f27fa896bca50dbc4e99cf3732967cec387a7a0d5e3486c09673fe8c6"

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
if [ -z "${JNA_JAR:-}" ]; then
  fetch "https://repo1.maven.org/maven2/net/java/dev/jna/jna/$jna_version/jna-$jna_version.jar" \
    "$tools/jna.jar" "$jna_sha256"
  JNA_JAR="$tools/jna.jar"
fi
stdlib="$(dirname "$KOTLINC")/../lib/kotlin-stdlib.jar"

target="$root/target/bench"
cargo build --release -p sumi-ffi --features jni --target-dir "$target"
case "$(uname -s)" in
  Darwin) lib="$target/release/libsumi_ffi.dylib" ;;
  *) lib="$target/release/libsumi_ffi.so" ;;
esac
cargo run -q -p sumi-ffi --features bindgen --bin uniffi-bindgen --target-dir "$target" -- \
  generate --library "$lib" --config crates/sumi-ffi/uniffi.toml \
  --language kotlin --no-format --out-dir "$out/uniffi"

bench="$root/bindings-tests/kotlin/Bench.kt"
"$KOTLINC" -nowarn "$root"/android/sumi-compose/src/main/kotlin/agency/kumi/sumi/ffi/*.kt "$bench" \
  -d "$out/jni.jar"
"$KOTLINC" -nowarn "$out/uniffi/agency/kumi/sumi/ffi/sumi_ffi.kt" "$bench" \
  -cp "$JNA_JAR" -d "$out/jna.jar"

fixtures="$root/crates/sumi-core/tests/fixtures"
java -Djna.library.path="$target/release" -cp "$out/jna.jar:$JNA_JAR:$stdlib" BenchKt "$fixtures" >"$out/jna.tsv"
java -Djava.library.path="$target/release" -cp "$out/jni.jar:$stdlib" BenchKt "$fixtures" >"$out/jni.tsv"

{
  echo "### Kotlin bindings on the host JVM, microseconds"
  echo
  echo "| Case | JNA + UniFFI (before) | JNI + flat format | Ratio |"
  echo "| :--- | ---: | ---: | ---: |"
  paste "$out/jna.tsv" "$out/jni.tsv" | awk -F '\t' '{ printf "| %s | %s | %s | %.1fx |\n", $1, $2, $4, $2 / $4 }'
  echo
  ffi_bytes() { unzip -l "$1" | awk '$4 ~ /^agency\/kumi\/sumi\/ffi\// { n += $1 } END { print n }'; }
  echo "Compiled binding classes (package agency.kumi.sumi.ffi, uncompressed, before R8):"
  echo "$(ffi_bytes "$out/jna.jar") bytes generated for JNA, plus $(stat -c %s "$JNA_JAR") bytes of JNA's own jar;"
  echo "$(ffi_bytes "$out/jni.jar") bytes hand-written for JNI."
  echo
  echo "Streaming rows are per push, with SumiStreamState's options; the last row is per parse."
  echo "$(java -version 2>&1 | grep -v "^Picked up" | head -1), $(uname -m). Only the ratio carries over to ART on a device."
} | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
