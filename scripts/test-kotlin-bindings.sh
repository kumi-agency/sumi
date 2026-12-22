#!/usr/bin/env bash
# Compiles the hand-written Kotlin bindings (android/sumi-compose, package
# agency.kumi.sumi.ffi) together with a smoke test and runs it on the JVM
# against the host build of libsumi_ffi, through JNI. The library is built
# like the Android one: with the `jni` feature and without the C exports. The test
# also decodes the golden files in crates/sumi-ffi/tests/golden.
#
# Needs a JDK (17+). Set KOTLINC to use a local compiler; otherwise a pinned
# release is downloaded into build/tools and checked by SHA-256.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
tools="$root/build/tools"
mkdir -p "$tools"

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

# A separate target directory, so that this build does not replace the
# default-feature (C exports) library of the host.
cargo build --release -p sumi-ffi --no-default-features --features jni,highlight,math,diagrams \
  --target-dir "$root/target/jni"

"$KOTLINC" -nowarn \
  "$root"/android/sumi-compose/src/main/kotlin/agency/kumi/sumi/ffi/*.kt \
  "$root/bindings-tests/kotlin/Smoke.kt" \
  "$root/bindings-tests/kotlin/Golden.kt" \
  -d "$root/build/kotlin-smoke.jar"

java -Djava.library.path="$root/target/jni/release" \
  -cp "$root/build/kotlin-smoke.jar:$stdlib" SmokeKt "$root/crates/sumi-ffi/tests/golden"
