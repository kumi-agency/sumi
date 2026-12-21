#!/usr/bin/env bash
# Checks a built SumiApp APK: the native library for every ABI, the package
# name, the ways other apps can open files in it, and its permissions.
#
# Usage: app/android/scripts/check-apk.sh path/to/sumi-app.apk
# Needs aapt2 from the Android SDK build tools (ANDROID_HOME).
set -euo pipefail

apk="$1"
build_tools="$(ls -d "${ANDROID_HOME:?}"/build-tools/*/ | sort -V | tail -n 1)"
aapt2="${build_tools}aapt2"

fail() {
  echo "check-apk: $*" >&2
  exit 1
}

listing="$(unzip -l "$apk")"
for abi in arm64-v8a armeabi-v7a x86_64 x86; do
  grep -q "lib/$abi/libsumi_ffi.so" <<<"$listing" || fail "no libsumi_ffi.so for $abi"
done

package="$("$aapt2" dump packagename "$apk")"
[[ "$package" == "agency.kumi.sumi.app" ]] || fail "package is $package"

manifest="$("$aapt2" dump xmltree --file AndroidManifest.xml "$apk")"
for needed in \
  android.intent.action.MAIN \
  android.intent.category.LAUNCHER \
  android.intent.action.VIEW \
  android.intent.action.SEND \
  '"content"' \
  '"text/markdown"' \
  '"text/x-markdown"' \
  '"text/plain"'; do
  grep -qF -- "$needed" <<<"$manifest" || fail "the manifest has no $needed"
done

# The permissions are the network, for web images, and those the Google
# Play Billing library adds for SumiApp Pro: billing and the network state.
# AndroidX adds a permission of the app's own to protect its receivers; that
# one is allowed.
permissions="$("$aapt2" dump permissions "$apk" | grep -o "uses-permission: name='[^']*'" | sed "s/.*name='//; s/'$//" | grep -v "^agency\.kumi\.sumi\.app\." | sort -u | tr '\n' ' ' | sed 's/ $//')"
[[ "$permissions" == "android.permission.ACCESS_NETWORK_STATE android.permission.INTERNET com.android.vending.BILLING" ]] || fail "unexpected permissions: $permissions"

echo "check-apk: $apk"
echo "  package $package, native library for 4 ABIs, Open with and Share filters, permissions: $permissions"
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  {
    echo "### $(basename "$apk")"
    echo
    echo "| Entry | Bytes |"
    echo "| :--- | ---: |"
    echo "| Whole APK | $(stat -c %s "$apk") |"
    unzip -l "$apk" | awk '$4 ~ /^(classes[0-9]*\.dex|lib\/.+\.so)$/ { printf "| %s | %s |\n", $4, $1 }'
  } >>"$GITHUB_STEP_SUMMARY"
fi
