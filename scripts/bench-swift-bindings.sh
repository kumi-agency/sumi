#!/usr/bin/env bash
# Benchmarks the Swift bindings on the host: streaming pushes and a whole
# parse through the public API (bindings-tests/swift/Bench.swift), and the
# size of the linked, stripped benchmark program, which holds the bindings
# and the parts of libsumi_ffi they use. Prints a Markdown table (also
# appended to the GitHub job summary).
#
# The benchmark is compiled with swiftc -O together with the SumiFFI sources
# and linked against the release static library, like an app would be.
#
# To compare with another build of the bindings, such as those of an older
# commit, set SUMI_BENCH_BASELINE to a directory holding:
#   sources/*.swift   that build's SumiFFI sources
#   include/          its C header and module.modulemap (module SumiFFIC)
#   lib/libsumi_ffi.a its static library
# and SUMI_BENCH_BASELINE_NAME to the name of its column.
#
# Needs Swift 5.9+ (macOS with Xcode, or a Swift toolchain on Linux).
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
out="$root/build/swift-bench"
rm -rf "$out"
mkdir -p "$out"

target="$root/target/swift-bench"
cargo build --release -p sumi-ffi --target-dir "$target"

size_of() { wc -c <"$1" | tr -d ' '; }

# Drop unused code like an app build in Xcode does (DEAD_CODE_STRIPPING).
link_flags=()
[ "$(uname -s)" = Darwin ] && link_flags=(-Xlinker -dead_strip)

# build NAME SOURCES_DIR INCLUDE_DIR LIB_DIR: builds, runs and measures.
build() {
  local name="$1" sources="$2" include="$3" dir="$out/$1"
  mkdir -p "$dir/lib"
  # The static library alone, so that the linker cannot pick the dylib.
  cp "$4/libsumi_ffi.a" "$dir/lib/"
  swiftc -O -wmo -parse-as-library -module-name SumiBench \
    -I "$include" "$sources"/*.swift bindings-tests/swift/Bench.swift \
    -L "$dir/lib" -lsumi_ffi "${link_flags[@]}" -o "$dir/bench"
  "$dir/bench" crates/sumi-core/tests/fixtures >"$dir/times.tsv"
  cp "$dir/bench" "$dir/bench-stripped"
  strip "$dir/bench-stripped"
  size_of "$dir/lib/libsumi_ffi.a" >"$dir/lib-size"
  size_of "$dir/bench-stripped" >"$dir/exe-size"
}

build current apple/Sources/SumiFFI crates/sumi-ffi/include "$target/release"
columns=(current)
names=("C ABI + flat format")
if [ -n "${SUMI_BENCH_BASELINE:-}" ]; then
  b="$SUMI_BENCH_BASELINE"
  build baseline "$b/sources" "$b/include" "$b/lib"
  columns=(baseline current)
  names=("${SUMI_BENCH_BASELINE_NAME:-baseline}" "C ABI + flat format")
fi

kib() { awk -v b="$1" 'BEGIN { printf "%.0f KiB", b / 1024 }'; }
{
  echo "### Swift bindings on the host"
  echo
  if [ "${#columns[@]}" = 2 ]; then
    echo "| Microseconds | ${names[0]} | ${names[1]} | Ratio |"
    echo "| :--- | ---: | ---: | ---: |"
    paste "$out/baseline/times.tsv" "$out/current/times.tsv" |
      awk -F '\t' '{ printf "| %s | %s | %s | %.1fx |\n", $1, $2, $4, $2 / $4 }'
    echo
    echo "| Bytes | ${names[0]} | ${names[1]} | Change |"
    echo "| :--- | ---: | ---: | ---: |"
    for what in lib exe; do
      before=$(cat "$out/baseline/$what-size")
      after=$(cat "$out/current/$what-size")
      label="libsumi_ffi.a (host)"
      [ "$what" = exe ] && label="Stripped benchmark program"
      echo "| $label | $before ($(kib "$before")) | $after ($(kib "$after")) | $(kib $(( after - before ))) |"
    done
  else
    echo "| Microseconds | ${names[0]} |"
    echo "| :--- | ---: |"
    awk -F '\t' '{ printf "| %s | %s |\n", $1, $2 }' "$out/current/times.tsv"
    echo
    echo "| Bytes | ${names[0]} |"
    echo "| :--- | ---: |"
    echo "| libsumi_ffi.a (host) | $(kib "$(cat "$out/current/lib-size")") |"
    echo "| Stripped benchmark program | $(kib "$(cat "$out/current/exe-size")") |"
  fi
  echo
  echo "Streaming rows are per push, with SumiStream's options; the parse row is per parse."
  echo "The benchmark program links the bindings and the parts of libsumi_ffi they use."
  echo "$(swiftc --version 2>&1 | head -1), $(uname -sm)."
} | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
