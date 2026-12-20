#!/usr/bin/env bash
# Prints the ids of an available iPhone and iPad simulator on the newest iOS
# runtime, as GitHub Actions outputs:
#   iphone=<udid>
#   ipad=<udid>
# The names are printed to stderr for the log.
set -euo pipefail

xcrun simctl list devices available --json | python3 -c '
import json, re, sys

devices = json.load(sys.stdin)["devices"]

def version(runtime):
    match = re.search(r"iOS-(\d+)-(\d+)", runtime)
    return tuple(int(part) for part in match.groups()) if match else None

runtimes = sorted((r for r in devices if version(r) and devices[r]), key=version, reverse=True)
if not runtimes:
    sys.exit("No iOS simulator runtime is installed")

def pick(prefix, preferred):
    for runtime in runtimes:
        candidates = [d for d in devices[runtime] if d["name"].startswith(prefix)]
        for word in preferred:
            for device in candidates:
                if word in device["name"]:
                    return runtime, device
        if candidates:
            return runtime, candidates[0]
    sys.exit("No " + prefix + " simulator is available")

for key, prefix, preferred in [("iphone", "iPhone", ["Pro", ""]), ("ipad", "iPad", ["iPad Pro", "iPad Air", ""])]:
    runtime, device = pick(prefix, preferred)
    print(key + "=" + device["udid"])
    print(key + ": " + device["name"] + " (" + runtime.split(".")[-1] + ")", file=sys.stderr)
'
