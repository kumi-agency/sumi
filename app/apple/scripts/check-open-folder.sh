#!/usr/bin/env bash
# Checks that a built SumiApp.app opens folders sent by the system, the way
# Finder's Open With and dropping on the Dock icon send them:
#
# - Info.plist declares folders (public.folder) as a Viewer type with the
#   Alternate rank, so Finder stays the default app for folders;
# - Launch Services offers SumiApp for a folder once the app is registered;
# - `open -a SumiApp FOLDER` opens a folder window when the app is not
#   running and when it is, saves the folder as a recent folder (which needs
#   the sandbox grant that comes with the folder), brings the existing
#   window back instead of opening a second one for the same folder, and
#   still opens Markdown files as documents;
# - without SumiApp Pro, a new window takes the place of the one before, so
#   the app keeps one window.
#
# The first part runs with Pro unlocked by the debug setting
# SUMI_UITEST_PRO=unlocked, so that every window stays open.
#
#   app/apple/scripts/check-open-folder.sh path/to/SumiApp.app
set -euo pipefail

app=$(cd "${1:?usage: check-open-folder.sh path/to/SumiApp.app}" && pwd -P)
here=$(cd "$(dirname "$0")/.." && pwd)

python3 - "$app/Contents/Info.plist" <<'PY'
import plistlib, sys
with open(sys.argv[1], "rb") as f:
    info = plistlib.load(f)

def fail(message):
    sys.exit("Info.plist: " + message)

types = info.get("CFBundleDocumentTypes", [])
folders = [t for t in types if "public.folder" in t.get("LSItemContentTypes", [])]
if len(folders) != 1:
    fail(f"wanted one document type for public.folder, found {len(folders)}")
folder = folders[0]
if folder.get("CFBundleTypeRole") != "Viewer":
    fail(f"folders have the role {folder.get('CFBundleTypeRole')!r}, wanted 'Viewer' (read only)")
if folder.get("LSHandlerRank") != "Alternate":
    fail(f"folders have the rank {folder.get('LSHandlerRank')!r}, wanted 'Alternate' (Finder stays the default)")
if "NSDocumentClass" in folder:
    fail("folders must open in folder windows, not as documents")
if any(t in folder["LSItemContentTypes"] for t in ("public.directory", "com.apple.package", "public.item")):
    fail(f"folders claim more than folders: {folder['LSItemContentTypes']}")
markdown = [t for t in types if "net.daringfireball.markdown" in t.get("LSItemContentTypes", [])]
if not markdown:
    fail("Markdown files are no longer declared")
print("Info.plist opens folders:", ", ".join(folder["LSItemContentTypes"]),
      f"({folder['CFBundleTypeRole']}, {folder['LSHandlerRank']})")
PY

work=$(mktemp -d)
pid=""
cleanup() {
  if [ -n "$pid" ]; then kill "$pid" 2>/dev/null || true; fi
  rm -rf "$work" "$HOME/SumiOpenCheck"
}
trap cleanup EXIT

swiftc -O -o "$work/open-check" "$here/scripts/open-check.swift"

# Folders under the home folder, whose path has no symbolic links, so that
# the path the app saves is the one written here.
root="$HOME/SumiOpenCheck"
rm -rf "$root"
mkdir -p "$root/Notes/guide" "$root/Journal"
printf '# Notes\n\nSee [the guide](guide/intro.md).\n' > "$root/Notes/README.md"
printf '# Intro\n' > "$root/Notes/guide/intro.md"
printf '# Journal\n' > "$root/Journal/today.md"
printf '# Loose\n' > "$root/loose.md"

# Launch Services: register the app as installing it would, then ask which
# apps open a folder.
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$lsregister" -f "$app"
offered=""
for _ in $(seq 1 10); do
  offered=$("$work/open-check" apps "$root/Notes")
  grep -qxF "$app" <<< "$offered" && break
  sleep 1
done
if ! grep -qxF "$app" <<< "$offered"; then
  echo "Launch Services does not offer SumiApp for a folder. It offers:" >&2
  echo "$offered" >&2
  exit 1
fi
echo "Launch Services offers SumiApp for folders."

bundle_id=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$app/Contents/Info.plist")
executable=$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" "$app/Contents/Info.plist")
prefs="$HOME/Library/Containers/$bundle_id/Data/Library/Preferences/$bundle_id"

diagnose() {
  echo "--- windows: $(windows)" >&2
  "$work/open-check" list "$pid" >&2 || true
  echo "--- recent folders:" >&2
  defaults read "$prefs" RecentFolders >&2 2>&1 || true
  echo "--- log:" >&2
  log show --last 2m --style compact --predicate "process == \"$executable\"" 2>/dev/null | tail -n 60 >&2 || true
}

windows() { "$work/open-check" windows "$pid"; }

# Waits until the app shows `want` windows.
wait_windows() {
  local want=$1 what=$2
  for _ in $(seq 1 20); do
    [ "$(windows)" -eq "$want" ] && return 0
    sleep 1
  done
  echo "$what: wanted $want windows, the app shows $(windows)" >&2
  diagnose
  exit 1
}

# Waits until the folder at $1 is a recent folder.
wait_recent() {
  for _ in $(seq 1 20); do
    # defaults quotes a path or not, so look for both.
    defaults read "$prefs" RecentFolders 2>/dev/null | grep -qF -e "$1;" -e "$1\";" && return 0
    sleep 1
  done
  echo "$1 was not saved as a recent folder" >&2
  diagnose
  exit 1
}

pkill -x "$executable" 2>/dev/null || true
sleep 1
defaults delete "$prefs" RecentFolders 2>/dev/null || true

# Not running: the folder arrives while the app launches.
open -a "$app" --env SUMI_UITEST_PRO=unlocked "$root/Notes" --args -ApplePersistenceIgnoreState YES
for _ in $(seq 1 30); do
  pid=$(pgrep -x "$executable" | head -n 1 || true)
  [ -n "$pid" ] && break
  sleep 1
done
if [ -z "$pid" ]; then
  echo "SumiApp did not start" >&2
  exit 1
fi
wait_recent "$root/Notes"
for _ in $(seq 1 20); do
  [ "$(windows)" -ge 1 ] && break
  sleep 1
done
if [ "$(windows)" -lt 1 ]; then
  echo "Opening a folder at launch shows no window" >&2
  diagnose
  exit 1
fi
sleep 2
base=$(windows)
echo "Launched with a folder: $base window(s), saved as a recent folder."
"$work/open-check" list "$pid"

# Running: the same folder again brings its window back.
open -a "$app" "$root/Notes/"
sleep 4
if [ "$(windows)" -ne "$base" ]; then
  echo "Opening the same folder again changed the windows from $base to $(windows)" >&2
  diagnose
  exit 1
fi
echo "The same folder again keeps $base window(s)."

# Running: another folder opens its own window.
open -a "$app" "$root/Journal"
wait_recent "$root/Journal"
wait_windows $((base + 1)) "Another folder"
echo "Another folder opens a second folder window."

# Files still open as documents.
open -a "$app" "$root/loose.md"
wait_windows $((base + 2)) "A Markdown file"
echo "A Markdown file still opens as a document."

if ! kill -0 "$pid" 2>/dev/null; then
  echo "SumiApp quit during the check" >&2
  exit 1
fi
echo "SumiApp opens folders sent by the system."

# Without Pro: one window, the newest.
pkill -x "$executable" 2>/dev/null || true
sleep 2
open -a "$app" "$root/Notes" --args -ApplePersistenceIgnoreState YES
pid=""
for _ in $(seq 1 30); do
  pid=$(pgrep -x "$executable" | head -n 1 || true)
  [ -n "$pid" ] && break
  sleep 1
done
if [ -z "$pid" ]; then
  echo "SumiApp did not start without Pro" >&2
  exit 1
fi
wait_windows "$base" "A folder without Pro"
open -a "$app" "$root/Journal"
sleep 4
wait_windows "$base" "Another folder without Pro"
open -a "$app" "$root/loose.md"
sleep 4
wait_windows "$base" "A Markdown file without Pro"
echo "Without Pro a new window takes the place of the one before."
pkill -x "$executable" 2>/dev/null || true
