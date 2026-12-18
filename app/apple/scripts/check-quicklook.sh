#!/usr/bin/env bash
# Checks the Quick Look preview extension inside a built SumiApp.app: it is
# embedded in Contents/PlugIns, declares the Markdown preview the app's
# Info.plist types back, is signed with exactly the App Sandbox entitlements
# in SumiQuickLook.entitlements, and the system can register it.
#
#   app/apple/scripts/check-quicklook.sh path/to/SumiApp.app
set -euo pipefail

app=${1:?usage: check-quicklook.sh path/to/SumiApp.app}
here=$(cd "$(dirname "$0")/.." && pwd)
appex="$app/Contents/PlugIns/SumiQuickLook.appex"

if [ ! -d "$appex" ]; then
  echo "No Quick Look extension at $appex" >&2
  exit 1
fi

python3 - "$app/Contents/Info.plist" "$appex/Contents/Info.plist" <<'PY'
import plistlib, sys
with open(sys.argv[1], "rb") as f:
    app = plistlib.load(f)
with open(sys.argv[2], "rb") as f:
    ext = plistlib.load(f)

def fail(message):
    sys.exit("Quick Look extension: " + message)

app_id, ext_id = app["CFBundleIdentifier"], ext["CFBundleIdentifier"]
if not ext_id.startswith(app_id + "."):
    fail(f"bundle identifier {ext_id} is not inside the app's {app_id}")
if ext.get("CFBundlePackageType") != "XPC!":
    fail(f"package type {ext.get('CFBundlePackageType')!r}, wanted 'XPC!'")
if ext.get("CFBundleShortVersionString") != app.get("CFBundleShortVersionString") \
        or ext.get("CFBundleVersion") != app.get("CFBundleVersion"):
    fail("version differs from the app's")
extension = ext.get("NSExtension", {})
if extension.get("NSExtensionPointIdentifier") != "com.apple.quicklook.preview":
    fail(f"extension point {extension.get('NSExtensionPointIdentifier')!r}")
if extension.get("NSExtensionPrincipalClass") != "SumiQuickLook.PreviewViewController":
    fail(f"principal class {extension.get('NSExtensionPrincipalClass')!r}")
attributes = extension.get("NSExtensionAttributes", {})
if attributes.get("QLIsDataBasedPreview") is not False:
    fail("not a view-based preview")
types = attributes.get("QLSupportedContentTypes", [])
declared = {t["UTTypeIdentifier"] for t in app.get("UTImportedTypeDeclarations", [])}
declared |= {t["UTTypeIdentifier"] for t in app.get("UTExportedTypeDeclarations", [])}
if "net.daringfireball.markdown" not in types:
    fail(f"does not preview Markdown: {types}")
missing = [t for t in types if t not in declared and not t.startswith("public.")]
if missing:
    fail(f"previews types the app does not declare: {missing}")
print(f"Quick Look extension {ext_id} previews: {', '.join(types)}")
PY

signed=$(mktemp)
trap 'rm -f "$signed"' EXIT
codesign -d --entitlements - --xml "$appex" > "$signed"
python3 - "$signed" "$here/SumiQuickLook.entitlements" <<'PY'
import plistlib, sys
with open(sys.argv[1], "rb") as f:
    signed = plistlib.load(f)
with open(sys.argv[2], "rb") as f:
    wanted = plistlib.load(f)
# Ad-hoc signing may add get-task-allow to debug builds.
signed.pop("com.apple.security.get-task-allow", None)
if signed != wanted:
    sys.exit(f"Signed extension entitlements differ from SumiQuickLook.entitlements:\n  signed: {signed}\n  wanted: {wanted}")
print("Extension entitlements:", ", ".join(sorted(signed)))
PY

# The app and everything in it is signed and sealed.
codesign --verify --deep --strict "$app"

# Debug builds put the code in a .debug.dylib next to a small executable,
# so look at every Mach-O file in Contents/MacOS. The output is captured
# first: `grep -q` closing the pipe early would fail the pipeline.
symbols=""
libraries=""
for file in "$appex"/Contents/MacOS/*; do
  symbols+=$(nm "$file" 2>/dev/null || true)
  libraries+=$(otool -L "$file" 2>/dev/null || true)
done
if ! grep -q 'PreviewViewController' <<< "$symbols"; then
  echo "The extension has no PreviewViewController class" >&2
  exit 1
fi
if ! grep -q '/Quartz.framework/' <<< "$libraries"; then
  echo "The extension does not link Quartz (QuickLookUI)" >&2
  exit 1
fi

# Register the extension the way Launch Services does when the app is
# installed, and look it up.
ext_id=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$appex/Contents/Info.plist")
pluginkit -a "$appex"
found=""
for _ in $(seq 1 10); do
  found=$(pluginkit -m -A -D -v -i "$ext_id" || true)
  [ -n "$found" ] && break
  sleep 1
done
if [ -z "$found" ]; then
  echo "pluginkit does not list $ext_id after registering it" >&2
  exit 1
fi
echo "Registered: $found"
