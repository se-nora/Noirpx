#!/bin/sh
# Copy the committed sound-effect takes the game plays into the app's audio
# resources, unchanged, and write their takes, regions and gains into
# AudioManifest.json. Validates every table row before writing anything; a
# second run changes nothing.
#
# Usage: bundle-sfx-assets.sh [--source DIR] [--dest DIR]
set -eu

root="$(cd "$(dirname "$0")/.." && pwd)"
source_dir="$root/Assets/audio/sfx"
dest_dir="$root/AppleHost/Resources/Audio"

usage() { echo "usage: $0 [--source DIR] [--dest DIR]" >&2; exit 2; }

while [ $# -gt 0 ]; do
    case "$1" in
        --source) [ $# -ge 2 ] || usage; source_dir="$2"; shift 2 ;;
        --dest) [ $# -ge 2 ] || usage; dest_dir="$2"; shift 2 ;;
        *) usage ;;
    esac
done

# One row per one-shot key: key | sound in the source manifest | gain
# [| retrigger ticks, default 4]. The gain balances the key within its group
# (wand, creature hurt, creature death, player, pickup, material): key levels in
# a group lie within 2 dB, and gain x peak stays at or below 0.99. Exceptions:
# `creatureHurt-crystalstalker` and `creatureHurt-smallworm` play at their peak
# ceiling, below their group.
# `scripts/measure-sfx-levels.py --propose --before <manifest>` prints the gains
# that rebalance that manifest; `SoundCatalogTests` checks them. "@name" is a
# procedural file already in the destination.
sfx_table='
explosionLow|material/explosion_small|1.08
explosionMedium|material/explosion_medium|1.67
explosionHigh|material/explosion_large|2.03
spellCast|wand/cast_magic_missile|0.82
spellCast-magic_missile|wand/cast_magic_missile|0.82
spellCast-firebolt|wand/cast_firebolt|0.82
spellCast-acid_spray|wand/cast_acid_spray|0.83
spellCast-blood_boil|wand/cast_blood_boil|0.82
spellCast-bomb|wand/cast_bomb|0.82
spellCast-dig_bolt|wand/cast_dig_bolt|0.82
spellCast-golden_touch|wand/cast_golden_touch|0.83
spellCast-gunpowder_blast|wand/cast_gunpowder_blast|0.82
spellCast-ice_shard|wand/cast_ice_shard|0.82
spellCast-lava_lob|wand/cast_lava_lob|0.83
spellCast-steam_cloud|wand/cast_steam_cloud|0.82
spellCast-waterjet|wand/cast_waterjet|0.83
creatureHurt-crawler|creature/crawler_hurt|1.24
creatureDeath-crawler|creature/crawler_death|1.16
creatureHurt-basher|creature/basher_hurt|1.30
creatureDeath-basher|creature/basher_death|1.16
creatureHurt-scuttler|creature/scuttler_hurt|1.10
creatureDeath-scuttler|creature/scuttler_death|1.16
creatureHurt-bounder|creature/bounder_hurt|1.25
creatureDeath-bounder|creature/bounder_death|1.16
creatureHurt-skitter|creature/skitter_hurt|1.30
creatureDeath-skitter|creature/skitter_death|1.15
creatureHurt-emberwing|creature/emberwing_hurt|1.31
creatureDeath-emberwing|creature/emberwing_death|1.17
creatureHurt-slimeskimmer|creature/slimeskimmer_hurt|1.30
creatureDeath-slimeskimmer|creature/slimeskimmer_death|1.15
creatureHurt-crystalstalker|creature/crystalstalker_hurt|1.11
creatureDeath-crystalstalker|creature/crystalstalker_death|1.12
creatureHurt-spitling|creature/spitling_hurt|1.17
creatureDeath-spitling|creature/spitling_death|1.15
creatureHurt-chargeshade|creature/chargeshade_hurt|1.30
creatureDeath-chargeshade|creature/chargeshade_death|1.15
creatureHurt-burstback|creature/burstback_hurt|1.18
creatureDeath-burstback|creature/burstback_death|1.15
creatureHurt-turretmoth|creature/turretmoth_hurt|1.30
creatureDeath-turretmoth|creature/turretmoth_death|1.15
creatureHurt-healmender|creature/healmender_hurt|1.30
creatureDeath-healmender|creature/healmender_death|1.15
creatureHurt-cowardmite|creature/cowardmite_hurt|1.34
creatureDeath-cowardmite|creature/cowardmite_death|1.16
creatureHurt-suicidegrub|creature/suicidegrub_hurt|1.29
creatureDeath-suicidegrub|creature/suicidegrub_death|1.14
creatureHurt-smallworm|creature/smallworm_hurt|1.10
creatureDeath-smallworm|creature/smallworm_death|1.11
creatureHurt-largeworm|creature/largeworm_hurt|1.29
creatureDeath-largeworm|creature/largeworm_death|1.15
creatureHurt-broodmaw|creature/broodmaw_hurt|1.30
creatureDeath-broodmaw|creature/broodmaw_death|1.15
creatureHurt-broodmite|creature/broodmite_hurt|1.20
creatureDeath-broodmite|creature/broodmite_death|1.15
creatureHurt-splitwing|creature/splitwing_hurt|1.30
creatureDeath-splitwing|creature/splitwing_death|1.15
creatureHurt-splitling|creature/splitling_hurt|1.30
creatureDeath-splitling|creature/splitling_death|1.15
creatureHurt-hexmage|creature/generic_hurt|1.30
creatureDeath-hexmage|creature/generic_death|1.15
creatureHurt-summoner|creature/generic_hurt|1.30
creatureDeath-summoner|creature/generic_death|1.15
creatureHurt-minion|creature/generic_hurt|1.30
creatureDeath-minion|creature/generic_death|1.15
creatureHurt|creature/generic_hurt|1.30
creatureDeath|creature/generic_death|1.15
impact-water|material/splash|1.05
impact-fire|material/ignite|0.74|45
impact-acid-rock|material/acid_sizzle|0.86|45
impact-acid-sand|material/acid_sizzle|0.86|45
impact-acid-corpse|material/acid_sizzle|0.86|45
impact-acid-topsoil|material/acid_sizzle|0.86|45
impact-acid-sandstone|material/acid_sizzle|0.86|45
impact-acid-denseRock|material/acid_sizzle|0.86|45
impact-acid-volcanicRock|material/acid_sizzle|0.86|45
impact-acid-permafrost|material/acid_sizzle|0.86|45
impact-acid-coal|material/acid_sizzle|0.86|45
impact-acid-wood|material/acid_sizzle|0.86|45
impact-lava-water|material/steam_hiss|0.76|45
impact-rock|material/rock_crumble|0.81|45
impact-sand|material/sand_pour|0.84|45
impact-lava|material/lava_bubble|0.85|45
materialContact|@material-contact.caf|1.0
playerHurt|player/hurt|1.08
playerDeath|player/death|1.11
goldPickup|pickup/gold|0.80|6
flaskCollect|pickup/flask_collect|0.83|6
flaskPour|pickup/flask_pour|0.78|6
flaskThrow|pickup/flask_throw|0.77
spellHit|wand/spell_hit|1.10
'

# One row per biome bed: key | sound in the source manifest | gain (at most 1,
# it is the player volume).
bed_table='
ambientBed-surface|ambience/surface|0.52
ambientBed-mine|ambience/mine|1.0
ambientBed-coal|ambience/coal|0.85
ambientBed-flooded|ambience/flooded|1.0
ambientBed-frozen|ambience/frozen|0.89
ambientBed-fungal|ambience/fungal|1.0
ambientBed-ember|ambience/ember|0.92
ambientBed-crystallab|ambience/crystallab|0.54
'

# One row per sustained loop: one-shot key|sound|take|gain (at most 1). The take
# is streamed and its region is copied verbatim, like a bed's.
loop_table='
impact-fire|material/fire|1|1.0
'

SFX_TABLE="$sfx_table" BED_TABLE="$bed_table" LOOP_TABLE="$loop_table" exec python3 - "$source_dir" "$dest_dir" <<'PY'
import filecmp
import json
import os
import shutil
import sys
from pathlib import Path

source_dir, dest_dir = Path(sys.argv[1]), Path(sys.argv[2])
manifest_path = dest_dir / "AudioManifest.json"
errors = []
# CoreAudio trims the AAC priming, so a take decodes this many frames before its recorded start_frame.
priming_frames = 2112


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
    return type(value) is int and value >= 0


def parse_gain(key, text, ceiling):
    try:
        gain = float(text)
    except ValueError:
        gain = 0.0
    if not 0 < gain <= ceiling:
        errors.append(f"{key}: gain {text} is outside (0, {ceiling}]")
    return gain


def takes_of(key, sound):
    takes = sorted((e for e in entries if e.get("sound") == sound and e.get("qa_pass") is True),
                   key=lambda entry: entry["take"])
    if not takes:
        errors.append(f"{key}: no take of {sound} passed QA")
    return takes


def check_source(entry):
    path = source_dir / entry["file"]
    if not path.is_file():
        errors.append(f"{path} is missing")
        return
    with path.open("rb") as file:
        if file.read(32).startswith(b"version https://git-lfs"):
            errors.append(f"{path} is a Git LFS pointer; run git lfs pull")
            return
    copies[entry["file"]] = path


def loop_region(entry, gain):
    check_source(entry)
    if (entry.get("loop") is not True or not is_frame_count(entry.get("loop_start_frame"))
            or not is_frame_count(entry.get("loop_frames")) or entry["loop_frames"] == 0):
        errors.append(f"{entry['file']} has no loop region")
        return None
    return {"resource": f"sfx/{entry['file']}", "loopStartFrame": entry["loop_start_frame"],
            "loopFrames": entry["loop_frames"], "gain": gain}


def rows(name, widths):
    for line in os.environ[name].split():
        fields = line.split("|")
        if len(fields) not in widths:
            fail([f"{name}: bad row {line}"])
        yield fields


# Validate everything before writing anything.
entries = load_json(source_dir / "manifest.json")
manifest = load_json(manifest_path)
copies = {}
sounds = {}
beds = {}
loops = {}

for key, sound, gain_text, *retrigger in rows("SFX_TABLE", (3, 4)):
    if key in sounds:
        errors.append(f"{key}: listed twice")
    gain = parse_gain(key, gain_text, 4)
    if sound.startswith("@"):
        resource = sound[1:]
        if not (dest_dir / resource).is_file():
            errors.append(f"{dest_dir / resource} is missing")
        takes = [{"resource": resource}]
    else:
        takes = []
        for entry in takes_of(key, sound):
            check_source(entry)
            if (entry.get("loop") is not False or not is_frame_count(entry.get("start_frame"))
                    or not is_frame_count(entry.get("frames")) or entry["frames"] == 0):
                errors.append(f"{entry['file']} has no one-shot region")
                continue
            start = max(0, entry["start_frame"] - priming_frames)
            frames = entry["start_frame"] + entry["frames"] - priming_frames - start
            if frames <= 0:
                errors.append(f"{entry['file']} lies inside the trimmed priming")
                continue
            takes.append({"resource": f"sfx/{entry['file']}", "startFrame": start, "frames": frames})
    sounds[key] = {"gain": gain, "retriggerTicks": int(retrigger[0]) if retrigger else 4,
                   "takes": takes}

for key, sound, gain_text in rows("BED_TABLE", (3,)):
    if key in beds:
        errors.append(f"{key}: listed twice")
    gain = parse_gain(key, gain_text, 1)
    takes = takes_of(key, sound)
    if len(takes) > 1:
        errors.append(f"{key}: a bed has one take, {sound} has {len(takes)}")
    for entry in takes[:1]:
        region = loop_region(entry, gain)
        if region:
            beds[key] = region

for key, sound, take_text, gain_text in rows("LOOP_TABLE", (4,)):
    if key in loops:
        errors.append(f"{key}: listed twice")
    if key not in sounds:
        errors.append(f"{key}: a loop needs a sound of the same key")
    gain = parse_gain(key, gain_text, 1)
    entry = next((e for e in entries if e.get("sound") == sound and e.get("take") == int(take_text)
                  and e.get("qa_pass") is True), None)
    if entry is None:
        errors.append(f"{key}: take {take_text} of {sound} did not pass QA")
        continue
    region = loop_region(entry, gain)
    if region:
        loops[key] = region

if errors:
    fail(sorted(set(errors)))

sfx_dir = dest_dir / "sfx"
total_bytes = 0
for name, path in copies.items():
    copy = sfx_dir / name
    if not (copy.is_file() and filecmp.cmp(path, copy, shallow=False)):
        copy.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(path, copy)
    total_bytes += copy.stat().st_size

for path in sorted(sfx_dir.rglob("*"), reverse=True):
    if path.is_dir():
        if not any(path.iterdir()):
            path.rmdir()
    elif path.relative_to(sfx_dir).as_posix() not in copies:
        path.unlink()

# Key order is kept, so every other entry stays as it was.
manifest["sounds"] = sounds
manifest["beds"] = beds
manifest["loops"] = loops
text = (json.dumps(manifest, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
if manifest_path.read_bytes() != text:
    manifest_path.write_bytes(text)

bed_files = {bed["resource"] for bed in beds.values()}
loop_files = {loop["resource"] for loop in loops.values()}
print(f"bundle-sfx-assets: {len(sounds)} sound keys, {len(beds)} beds, {len(loops)} loops; "
      f"{len(copies) - len(bed_files | loop_files)} one-shot files + {len(bed_files)} bed files + "
      f"{len(loop_files)} loop files = {len(copies)} files, "
      f"{total_bytes} bytes ({total_bytes / (1024 * 1024):.2f} MiB)")
PY
