#!/usr/bin/env bash
# Measures libsumi_ffi as built for Android, per ABI, and prints a Markdown
# table (also appended to the GitHub job summary): how much syntax
# highlighting adds.
#
# Builds stripped release libraries with cargo-ndk, like build-android.sh,
# for these feature sets: JNI with no highlighting, a few common languages,
# every language, every language with math layout, and all that with Mermaid
# diagrams (the Android default). Fails if the arm64-v8a library without math
# reaches 1 MB (1,000,000 bytes), the one with math 2.5 MB, or the default
# one 4.5 MB: math layout adds about 1.3 MB, and diagrams 1.8 MB.
# Without ANDROID_NDK_HOME and cargo-ndk it measures the host library
# instead, and checks no limit.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
out="$root/build/size"
rm -rf "$out"

jni="--no-default-features --features jni"
configs=(
  "none|$jni"
  "rust,swift,kotlin,javascript,python,shell,json|$jni,sumi-highlight/rust,sumi-highlight/swift,sumi-highlight/kotlin,sumi-highlight/javascript,sumi-highlight/python,sumi-highlight/shell,sumi-highlight/json"
  "all|$jni,highlight"
  "all, and math|$jni,highlight,math"
  "all, math and diagrams (default)|$jni,highlight,math,diagrams"
)
limit=1000000
math_limit=2500000
default_limit=4500000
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
  echo "### libsumi_ffi size (JNI build) by highlighting languages, math and diagrams"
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
      # Each row is compared with no highlighting.
      base=${sizes["0,$t"]}
      if [ "$i" = 0 ]; then
        row+=" $(( size / 1024 )) KiB |"
      else
        delta=$(( size - base ))
        sign="+"
        if [ "$delta" -lt 0 ]; then sign="-"; delta=$(( -delta )); fi
        row+=" $(( size / 1024 )) KiB ($sign$(( delta / 1024 )) KiB) |"
      fi
    done
    echo "$row"
  done
} | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"

check() { # config limit what
  local size=${sizes["$1,arm64-v8a"]:-}
  [ -n "$size" ] || return 0
  if [ "$size" -ge "$2" ]; then
    echo "arm64-v8a libsumi_ffi.so $3 is $size bytes, over the $2 byte limit" >&2
    exit 1
  fi
  echo "arm64-v8a libsumi_ffi.so $3: $size bytes, under the $2 byte limit"
}
check 2 "$limit" "without math"
check 3 "$math_limit" "with math"
check 4 "$default_limit" "with math and diagrams"
