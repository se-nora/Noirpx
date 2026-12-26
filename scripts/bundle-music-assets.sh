#!/bin/sh
# Copy the committed music loops and one-shot stingers into the app's audio
# resources, unchanged, and write the loop regions and the stinger sources into
# AudioManifest.json. Validates every table row before writing anything; a
# second run changes nothing.
#
# Usage: bundle-music-assets.sh [--source DIR] [--dest DIR]
set -eu

root="$(cd "$(dirname "$0")/.." && pwd)"
source_dir="$root/Assets/audio/music"
dest_dir="$root/AppleHost/Resources/Audio"

usage() { echo "usage: $0 [--source DIR] [--dest DIR]" >&2; exit 2; }

while [ $# -gt 0 ]; do
    case "$1" in
        --source) [ $# -ge 2 ] || usage; source_dir="$2"; shift 2 ;;
        --dest) [ $# -ge 2 ] || usage; dest_dir="$2"; shift 2 ;;
        *) usage ;;
    esac
done

# One row per bundled track: source key (path under the source directory,
# without .m4a) | asset name. AppleHost builds the asset names by the same rule.
table='
biome/surface/explore_a|music-surface-base
biome/surface/combat|music-surface-layer1
biome/surface/explore_b|music-surface-base-b
biome/mine/explore_a|music-mine-base
biome/mine/combat|music-mine-layer1
biome/mine/explore_b|music-mine-base-b
biome/coal/explore_a|music-coal-base
biome/coal/combat|music-coal-layer1
biome/coal/explore_b|music-coal-base-b
biome/flooded/explore_a|music-flooded-base
biome/flooded/combat|music-flooded-layer1
biome/flooded/explore_b|music-flooded-base-b
biome/frozen/explore_a|music-frozen-base
biome/frozen/combat|music-frozen-layer1
biome/frozen/explore_b|music-frozen-base-b
biome/fungal/explore_a|music-fungal-base
biome/fungal/combat|music-fungal-layer1
biome/fungal/explore_b|music-fungal-base-b
biome/ember/explore_a|music-ember-base
biome/ember/combat|music-ember-layer1
biome/ember/explore_b|music-ember-base-b
biome/crystallab/explore_a|music-crystallab-base
biome/crystallab/combat|music-crystallab-layer1
biome/crystallab/explore_b|music-crystallab-base-b
title/main_theme|music-title-a
title/nocturne|music-title-b
loading/descent_hum|music-loading
sandbox/workshop_a|music-sandbox-a
sandbox/workshop_b|music-sandbox-b
run_summary/aftermath|music-summary-a
run_summary/elegy|music-summary-b
sanctuary/hearth|music-hearth
state/low_health|music-state-low-health
'

# One row per bundled one-shot stinger, same shape: the asset name is
# music-sting- and the source file name with hyphens.
stingers='
sting/run_start|music-sting-run-start
sting/level_complete|music-sting-level-complete
sting/perk_taken|music-sting-perk-taken
sting/new_best|music-sting-new-best
sting/death|music-sting-death
'

MUSIC_TABLE="$table" STINGER_TABLE="$stingers" exec python3 - "$source_dir" "$dest_dir" <<'PY'
import filecmp
import json
import os
import shutil
import sys
from pathlib import Path

source_dir, dest_dir = Path(sys.argv[1]), Path(sys.argv[2])
rows = [line.split("|") for line in os.environ["MUSIC_TABLE"].split()]
stinger_rows = [line.split("|") for line in os.environ["STINGER_TABLE"].split()]
manifest_path = dest_dir / "AudioManifest.json"


def fail(messages):
    for message in messages:
        print(f"error: {message}", file=sys.stderr)
    sys.exit(1)


def load_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as error:
        fail([f"cannot read {path}: {error}"])


def is_frame_count(value):
    return type(value) is int


# Validate everything before writing anything.
entries = {entry.get("file"): entry for entry in load_json(source_dir / "manifest.json")}
manifest = load_json(manifest_path)
music = {}
stingers = {}
errors = []


def source_error(key):
    """The error for a source file that is missing or an LFS pointer, else None."""
    path = source_dir / f"{key}.m4a"
    if not path.is_file():
        return f"{path} is missing"
    with path.open("rb") as file:
        if file.read(32).startswith(b"version https://git-lfs"):
            return f"{path} is a Git LFS pointer; run git lfs pull"
    return None


for key, asset in rows:
    message = source_error(key)
    if message:
        errors.append(message)
        continue
    entry = entries.get(f"{key}.m4a")
    if (entry is None or entry.get("loop") is not True
            or not is_frame_count(entry.get("loop_start_frame"))
            or not is_frame_count(entry.get("loop_frames"))):
        errors.append(f"{key}.m4a has no loop region in {source_dir / 'manifest.json'}")
        continue
    music[asset] = {
        "source": key,
        "loopStartFrame": entry["loop_start_frame"],
        "loopFrames": entry["loop_frames"],
    }
for key, asset in stinger_rows:
    message = source_error(key)
    if message:
        errors.append(message)
        continue
    entry = entries.get(f"{key}.m4a")
    if (entry is None or entry.get("loop") is not False
            or entry.get("loop_start_frame") is not None
            or entry.get("loop_frames") is not None):
        errors.append(f"{key}.m4a is not a one-shot (loop:false, no loop region) in {source_dir / 'manifest.json'}")
        continue
    stingers[asset] = {"source": key}
if errors:
    fail(errors)

for key, asset in rows + stinger_rows:
    path = source_dir / f"{key}.m4a"
    copy = dest_dir / f"{asset}.m4a"
    if not (copy.is_file() and filecmp.cmp(path, copy, shallow=False)):
        shutil.copyfile(path, copy)

bundled = {f"{asset}.m4a" for _, asset in rows + stinger_rows}
for path in sorted(dest_dir.glob("music-*")):
    if path.suffix == ".caf" or (path.suffix == ".m4a" and path.name not in bundled):
        path.unlink()

# Key order is kept, so every entry that is not music stays as it was.
manifest["music"] = music
manifest["stingers"] = stingers
text = (json.dumps(manifest, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
if manifest_path.read_bytes() != text:
    manifest_path.write_bytes(text)
PY
