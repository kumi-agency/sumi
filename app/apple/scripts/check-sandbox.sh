#!/usr/bin/env bash
# Checks a built SumiApp.app: it must be signed with exactly the App Sandbox
# entitlements in SumiApp.entitlements, and start inside its sandbox
# container.
#
#   app/apple/scripts/check-sandbox.sh path/to/SumiApp.app
set -euo pipefail

app=${1:?usage: check-sandbox.sh path/to/SumiApp.app}
here=$(cd "$(dirname "$0")/.." && pwd)

signed=$(mktemp)
trap 'rm -f "$signed"' EXIT
codesign -d --entitlements - --xml "$app" > "$signed"

python3 - "$signed" "$here/SumiApp.entitlements" <<'PY'
import plistlib, sys
with open(sys.argv[1], "rb") as f:
    signed = plistlib.load(f)
with open(sys.argv[2], "rb") as f:
    wanted = plistlib.load(f)
# Ad-hoc signing may add get-task-allow to debug builds.
signed.pop("com.apple.security.get-task-allow", None)
if signed != wanted:
    sys.exit(f"Signed entitlements differ from SumiApp.entitlements:\n  signed: {signed}\n  wanted: {wanted}")
print("Entitlements:", ", ".join(sorted(signed)))
PY

bundle_id=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$app/Contents/Info.plist")
executable=$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" "$app/Contents/Info.plist")
container="$HOME/Library/Containers/$bundle_id"

"$app/Contents/MacOS/$executable" > /dev/null 2>&1 &
pid=$!
for _ in $(seq 1 30); do
  [ -d "$container/Data" ] && break
  sleep 1
done
sleep 2
if ! kill -0 "$pid" 2>/dev/null; then
  echo "SumiApp exited soon after launch" >&2
  exit 1
fi
kill "$pid"
wait "$pid" 2>/dev/null || true
if [ ! -d "$container/Data" ]; then
  echo "SumiApp did not start in the App Sandbox: no container at $container" >&2
  exit 1
fi
echo "SumiApp starts in its sandbox container ($container)."
