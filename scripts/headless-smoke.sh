#!/bin/sh
# Smoke test of the headless mode with the built Release app: captures title,
# settings, seed entry, an in-run world frame, inventory and pause, then checks
# the PNGs against manifest.json.
#
# usage: scripts/headless-smoke.sh [--wait-for-lock [seconds]]
#
# --wait-for-lock first waits (polling every 30 s, up to 24 h by default) until
# the screen is locked, and then requires every capture to say so. The script
# never locks or sleeps the screen itself.
#
# NOIRPX_APP overrides the app binary, NOIRPX_SMOKE_OUT the (new) output folder.
set -eu

root="$(cd "$(dirname "$0")/.." && pwd)"
app="${NOIRPX_APP:-$root/DerivedData/mac-release/Build/Products/Release/Noirpx.app/Contents/MacOS/Noirpx}"
require_lock=0
lock_wait=86400

usage() { echo "usage: $0 [--wait-for-lock [seconds]]" >&2; exit 64; }

if [ "$#" -gt 0 ]; then
    [ "$1" = "--wait-for-lock" ] && [ "$#" -le 2 ] || usage
    require_lock=1
    if [ "$#" -eq 2 ]; then
        case "$2" in ''|*[!0-9]*) usage ;; esac
        lock_wait="$2"
    fi
fi
[ -x "$app" ] || { echo "FAIL: no app binary at $app; build the Release app first" >&2; exit 1; }

screen_locked() {
    ioreg -a -n Root -d1 | python3 -c '
import os, plistlib, sys
users = plistlib.loads(sys.stdin.buffer.read()).get("IOConsoleUsers", [])
sys.exit(0 if any(u.get("kCGSSessionUserIDKey") == os.getuid() and u.get("CGSSessionScreenIsLocked")
                  for u in users) else 1)'
}

if [ "$require_lock" -eq 1 ]; then
    echo "waiting up to ${lock_wait}s for the screen to be locked"
    waited=0
    until screen_locked; do
        [ "$waited" -lt "$lock_wait" ] || { echo "FAIL: the screen was not locked within ${lock_wait}s"; exit 1; }
        step=$((lock_wait - waited))
        [ "$step" -le 30 ] || step=30
        sleep "$step"
        waited=$((waited + step))
    done
fi

out="${NOIRPX_SMOKE_OUT:-$root/.goal/headless-smoke/$(date '+%Y%m%d-%H%M%S')-$$}"
[ ! -e "$out" ] || { echo "FAIL: $out already exists" >&2; exit 1; }
mkdir -p "$out"

cat > "$out/smoke.script" <<'SCRIPT'
capture title
click-tag titleSettings
until screen=settings
capture settings
click-tag settingsClose
until screen=title
click-tag titleNewRun
capture seed-entry
click-tag titleSeedDigit:4
click-tag titleSeedDigit:2
click-tag titleSeedStart
until loaded
frames 90
capture world
key tab
capture inventory
key tab
key escape
until screen=paused
capture pause
quit
SCRIPT

status=0
"$app" --headless --out "$out" --script "$out/smoke.script" > "$out/replies.jsonl" 2> "$out/host.log" &
pid=$!
# The app is stopped (only this pid) if it never finishes. The limit must stay
# above the 600 s `until` default, so a stuck wait fails with its own message.
limit=900
waited=0
while kill -0 "$pid" 2>/dev/null; do
    if [ "$waited" -ge "$limit" ]; then
        kill "$pid" 2>/dev/null || true
        echo "FAIL: the app did not finish within ${limit}s; see $out"
        exit 1
    fi
    sleep 1
    waited=$((waited + 1))
done
wait "$pid" || status=$?
if [ "$status" -ne 0 ]; then
    echo "FAIL: the app exited with status $status; last reply:"
    tail -n 1 "$out/replies.jsonl"
    tail -n 5 "$out/host.log"
    echo "output: $out"
    exit 1
fi

python3 - "$out" "$require_lock" <<'PY'
import hashlib, json, os, struct, sys

out, require_lock = sys.argv[1], sys.argv[2] == "1"
expected = [("title", "title"), ("settings", "settings"), ("seed-entry", "title"),
            ("world", "playing"), ("inventory", "playing"), ("pause", "paused")]
problems = []
with open(os.path.join(out, "manifest.json")) as handle:
    manifest = json.load(handle)
captures = manifest["captures"]
if [c["file"] for c in captures] != [f"{name}.png" for name, _ in expected]:
    problems.append(f"captures listed: {[c['file'] for c in captures]}")
size = (round(manifest["size"]["width"] * manifest["scale"]), round(manifest["size"]["height"] * manifest["scale"]))
digests = set()
last_frame = 0
for capture, (name, screen) in zip(captures, expected):
    path = os.path.join(out, capture["file"])
    if not os.path.isfile(path):
        problems.append(f"{name}: missing PNG")
        continue
    data = open(path, "rb").read()
    if data[:8] != b"\x89PNG\r\n\x1a\n" or struct.unpack(">II", data[16:24]) != size:
        problems.append(f"{name}: not a {size[0]}x{size[1]} PNG")
    digest = hashlib.sha256(data).hexdigest()
    if digest != capture["sha256"]:
        problems.append(f"{name}: sha256 differs from the manifest")
    digests.add(digest)
    if capture["appScreen"] != screen:
        problems.append(f"{name}: appScreen {capture['appScreen']}, expected {screen}")
    if capture["frame"] <= last_frame:
        problems.append(f"{name}: frame index did not advance")
    last_frame = capture["frame"]
    if require_lock and capture["screenLocked"] is not True:
        problems.append(f"{name}: screenLocked is not true")
if len(digests) != len(expected):
    problems.append(f"only {len(digests)} distinct images for {len(expected)} captures")

locked = sum(c["screenLocked"] for c in captures)
for problem in problems:
    print(f"  {problem}")
print(f"{'FAIL' if problems else 'PASS'}: {len(captures)} captures at {size[0]}x{size[1]}, "
      f"{locked} with the screen locked, version {manifest['appVersion']} {manifest['buildConfiguration']}")
print(f"output: {out}")
sys.exit(1 if problems else 0)
PY
