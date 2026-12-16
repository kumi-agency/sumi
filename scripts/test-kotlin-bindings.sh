#!/usr/bin/env bash
# Compiles the generated Kotlin bindings together with a smoke test and runs
# it on the JVM against the host build of libsumi_ffi, through JNA.
#
# Needs a JDK (17+). Set KOTLINC and JNA_JAR to use local copies; otherwise
# pinned releases are downloaded into build/tools and checked by SHA-256.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
tools="$root/build/tools"
mkdir -p "$tools"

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

"$root/scripts/generate-bindings.sh" "$root/build/bindings"

"$KOTLINC" -nowarn \
  "$root/build/bindings/agency/kumi/sumi/ffi/sumi_ffi.kt" \
  "$root/bindings-tests/kotlin/Smoke.kt" \
  -cp "$JNA_JAR" -d "$root/build/kotlin-smoke.jar"

java -Djna.library.path="$root/target/release" \
  -cp "$root/build/kotlin-smoke.jar:$JNA_JAR:$stdlib" SmokeKt
