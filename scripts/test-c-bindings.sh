#!/usr/bin/env bash
# Tests the C interface that the Swift bindings use, without Swift:
#
# - every function that include/sumi_ffi.h declares is exported by the
#   library, and every exported sumi_* function is declared;
# - the header compiles as C11 and as C++ with warnings as errors;
# - bindings-tests/c/smoke.c, written against the header alone, passes with
#   AddressSanitizer, UBSan and (on Linux) LeakSanitizer, which catch buffers
#   or parsers that are leaked, freed twice or used after being freed.
#
# Runs on Linux and macOS with the system C compiler (CC to use another one).
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
out="$root/build/c"
include="$root/crates/sumi-ffi/include"
cc="${CC:-cc}"
rm -rf "$out"
mkdir -p "$out"

# The library as Apple platforms build it: default features, C exports.
target="$root/target/capi"
cargo build --release -p sumi-ffi --target-dir "$target"
lib="$target/release/libsumi_ffi.a"

# Every declared function links. Declarations start a line, as in
# "SumiBuffer sumi_parse(...".
declared=$(sed -nE 's/^[A-Za-z_][A-Za-z0-9_ ]*[ *](sumi_[a-z_]+)\(.*/\1/p' "$include/sumi_ffi.h" | sort -u)
{
  echo '#include "sumi_ffi.h"'
  echo '#include <stdio.h>'
  echo 'int main(void) {'
  for f in $declared; do echo "  printf(\"%p\\n\", (void *)$f);"; done
  echo '  return 0;'
  echo '}'
} >"$out/declared.c"

case "$(uname -s)" in
  Darwin) system_libs=(-framework CoreFoundation) ;;
  *) system_libs=(-lpthread -ldl -lm) ;;
esac
"$cc" -std=c11 -I "$include" "$out/declared.c" "$lib" "${system_libs[@]}" -o "$out/declared"
"$out/declared" >/dev/null

# Every exported sumi_* function is declared (Mach-O names start with "_").
exported=$({ nm -g "$lib" 2>/dev/null || true; } |
  awk '$2 == "T" { sub(/^_/, "", $3); if ($3 ~ /^sumi_/) print $3 }' | sort -u)
if [ -z "$exported" ]; then
  echo "nm listed no symbols of libsumi_ffi.a; checked only that the declared functions link:" >&2
  nm -g "$lib" 2>&1 | head -5 >&2 || true
elif [ "$declared" != "$exported" ]; then
  echo "sumi_ffi.h and libsumi_ffi.a disagree:" >&2
  diff <(echo "$declared") <(echo "$exported") >&2 || true
  exit 1
else
  echo "Header and library agree on $(echo "$declared" | wc -l | tr -d ' ') functions."
fi

echo '#include "sumi_ffi.h"' >"$out/header.c"
"$cc" -std=c11 -Wall -Wextra -Wpedantic -Werror -I "$include" -c "$out/header.c" -o "$out/header-c.o"
"$cc" -x c++ -std=c++17 -Wall -Wextra -Wpedantic -Werror -I "$include" -c "$out/header.c" -o "$out/header-cpp.o"

# LeakSanitizer runs on Linux only; on macOS the other checks still run.
asan_options="detect_leaks=1"
[ "$(uname -s)" = Darwin ] && asan_options=""
"$cc" -std=c11 -Wall -Wextra -Werror -g -O1 -fno-omit-frame-pointer \
  -fsanitize=address,undefined -I "$include" \
  bindings-tests/c/smoke.c "$lib" "${system_libs[@]}" -o "$out/smoke"
ASAN_OPTIONS="$asan_options" "$out/smoke"
