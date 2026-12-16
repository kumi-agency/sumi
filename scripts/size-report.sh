#!/usr/bin/env bash
# Measures how much syntax highlighting adds to libsumi_ffi, per Android ABI,
# and prints a Markdown table (also appended to the GitHub job summary).
#
# Builds stripped release libraries with cargo-ndk, like build-android.sh,
# for three feature sets: no highlighting, a few common languages, and every
# language (the default). Without ANDROID_NDK_HOME and cargo-ndk it
# measures the host library instead.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
out="$root/build/size"
rm -rf "$out"

configs=(
  "none|--no-default-features"
  "rust,swift,kotlin,javascript,python,shell,json|--no-default-features --features sumi-highlight/rust,sumi-highlight/swift,sumi-highlight/kotlin,sumi-highlight/javascript,sumi-highlight/python,sumi-highlight/shell,sumi-highlight/json"
  "all (default)|"
)
abis=(arm64-v8a armeabi-v7a x86_64 x86)

size_of() { wc -c <"$1" | tr -d ' '; }

declare -A sizes
if [ -n "${ANDROID_NDK_HOME:-}" ] && command -v cargo-ndk >/dev/null; then
  targets=("${abis[@]}")
  ndk_targets=()
  for abi in "${abis[@]}"; do ndk_targets+=(-t "$abi"); done
  for i in "${!configs[@]}"; do
    args="${configs[$i]#*|}"
    # shellcheck disable=SC2086 # word splitting is intended
    CARGO_PROFILE_RELEASE_STRIP=symbols cargo ndk "${ndk_targets[@]}" --platform 26 \
      -o "$out/$i" build --release -p sumi-ffi $args
    for abi in "${abis[@]}"; do
      sizes["$i,$abi"]=$(size_of "$out/$i/$abi/libsumi_ffi.so")
    done
  done
else
  echo "cargo-ndk or ANDROID_NDK_HOME missing: measuring the host library." >&2
  host="host ($(uname -m))"
  targets=("$host")
  for i in "${!configs[@]}"; do
    args="${configs[$i]#*|}"
    # shellcheck disable=SC2086 # word splitting is intended
    CARGO_PROFILE_RELEASE_STRIP=symbols CARGO_TARGET_DIR="$out/target-$i" \
      cargo build -q --release -p sumi-ffi $args
    for lib in "$out/target-$i/release/"libsumi_ffi.{so,dylib}; do
      if [ -f "$lib" ]; then sizes["$i,$host"]=$(size_of "$lib"); fi
    done
  done
fi

{
  echo "### libsumi_ffi size by highlighting languages"
  echo
  header="| Languages |"
  rule="| :--- |"
  for t in "${targets[@]}"; do header+=" $t |"; rule+=" ---: |"; done
  echo "$header"
  echo "$rule"
  for i in "${!configs[@]}"; do
    row="| ${configs[$i]%%|*} |"
    for t in "${targets[@]}"; do
      size=${sizes["$i,$t"]}
      base=${sizes["0,$t"]}
      if [ "$i" = 0 ]; then
        row+=" $(( size / 1024 )) KiB |"
      else
        row+=" $(( size / 1024 )) KiB (+$(( (size - base) / 1024 )) KiB) |"
      fi
    done
    echo "$row"
  done
} | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
