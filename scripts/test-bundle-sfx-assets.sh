#!/bin/sh
# Self-test of scripts/bundle-sfx-assets.sh on small fake sources in a
# temporary directory. The expected table is spelled out here, independently of
# the script's.
set -eu

bundle="$(cd "$(dirname "$0")" && pwd)/bundle-sfx-assets.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"

fail() { echo "FAIL: $*" >&2; [ ! -f out ] || cat out >&2; exit 1; }
listing() { (cd dest && find . -type f | sort | xargs shasum -a 256 --); }
run() { sh "$bundle" --source src --dest dest > out 2>&1; }

mkdir -p src dest/sfx/wand dest/sfx/old
printf 'sfx\n' > dest/spell.caf
printf 'contact\n' > dest/material-contact.caf
printf 'old\n' > dest/sfx/wand/cast_bomb_9.m4a
printf 'old\n' > dest/sfx/old/gone.m4a
cat > dest/AudioManifest.json <<'EOF'
{
  "version": 2,
  "assets": {
    "materialContact": "material-contact"
  },
  "defaults": {
    "spell": "spell"
  },
  "music": {}
}
EOF

# Fake sources: every take gets its own content and region, so a swapped row
# shows. Takes are listed in reverse to prove the ordering by take number.
python3 - <<'PY'
import json
from pathlib import Path

species = """crawler basher scuttler bounder skitter emberwing slimeskimmer crystalstalker
    spitling chargeshade burstback turretmoth healmender cowardmite suicidegrub smallworm
    largeworm broodmaw broodmite splitwing splitling""".split()
spells = """magic_missile firebolt acid_spray blood_boil bomb dig_bolt golden_touch
    gunpowder_blast ice_shard lava_lob steam_cloud waterjet""".split()
biomes = "surface mine coal flooded frozen fungal ember crystallab".split()

keys = {"explosionLow": "material/explosion_small", "explosionMedium": "material/explosion_medium",
        "explosionHigh": "material/explosion_large", "spellCast": "wand/cast_magic_missile"}
keys.update({f"spellCast-{spell}": f"wand/cast_{spell}" for spell in spells})
for name in species:
    keys[f"creatureHurt-{name}"] = f"creature/{name}_hurt"
    keys[f"creatureDeath-{name}"] = f"creature/{name}_death"
keys.update({"creatureHurt": "creature/generic_hurt", "creatureDeath": "creature/generic_death",
             "creatureHurt-hexmage": "creature/generic_hurt", "creatureDeath-hexmage": "creature/generic_death",
             "creatureHurt-summoner": "creature/generic_hurt", "creatureDeath-summoner": "creature/generic_death",
             "creatureHurt-minion": "creature/generic_hurt", "creatureDeath-minion": "creature/generic_death",
             "impact-water": "material/splash", "impact-fire": "material/ignite",
             "impact-acid-rock": "material/acid_sizzle", "impact-acid-sand": "material/acid_sizzle",
             "impact-acid-corpse": "material/acid_sizzle", "impact-lava-water": "material/steam_hiss",
             "impact-rock": "material/rock_crumble", "impact-sand": "material/sand_pour",
             "impact-lava": "material/lava_bubble"})
acid_tiers = "topsoil sandstone denseRock volcanicRock permafrost coal wood".split()
keys.update({f"impact-acid-{tier}": "material/acid_sizzle" for tier in acid_tiers})
keys.update({"playerHurt": "player/hurt", "playerDeath": "player/death", "goldPickup": "pickup/gold",
             "flaskCollect": "pickup/flask_collect", "flaskPour": "pickup/flask_pour",
             "flaskThrow": "pickup/flask_throw", "spellHit": "wand/spell_hit"})

entries, takes, number = [], {}, 0
for sound in sorted(set(keys.values())):
    takes[sound] = []
    for take in (3, 2, 1):
        number += 1
        passed = not (sound == "creature/healmender_hurt" and take == 2)
        # The bundled region is the recorded one moved back by the 2112 priming frames
        # CoreAudio trims, cut at the first decoded frame.
        start, region = (4000, (1888, 1000 + number)) if take == 2 else (2048, (0, 936 + number))
        entries.append({"file": f"{sound}_{take}.m4a", "sound": sound, "take": take, "qa_pass": passed,
                        "loop": False, "start_frame": start, "frames": 1000 + number})
        if passed:
            takes[sound].insert(0, {"resource": f"sfx/{sound}_{take}.m4a",
                                    "startFrame": region[0], "frames": region[1]})
beds = {}
for biome in biomes:
    number += 1
    entries.append({"file": f"ambience/{biome}.m4a", "sound": f"ambience/{biome}", "take": 1,
                    "qa_pass": True, "loop": True, "loop_start_frame": 44100, "loop_frames": 1000 + number})
    beds[f"ambientBed-{biome}"] = {"resource": f"sfx/ambience/{biome}.m4a",
                                   "loopStartFrame": 44100, "loopFrames": 1000 + number}
# Both fire takes pass QA; only take 1 is looped. Listed in reverse like the rest.
for take, frames in ((2, 690547), (1, 702677)):
    entries.append({"file": f"material/fire_{take}.m4a", "sound": "material/fire", "take": take,
                    "qa_pass": True, "loop": True, "loop_start_frame": 44100, "loop_frames": frames})
loop_files = {"sfx/material/fire_1.m4a"}
# A sound no key plays is not bundled.
entries.append({"file": "ui/click_1.m4a", "sound": "ui/click", "take": 1, "qa_pass": True,
                "loop": False, "start_frame": 2048, "frames": 10})

for entry in entries:
    path = Path("src") / entry["file"]
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(f"take {entry['file']}\n")
json.dump(entries, open("src/manifest.json", "w"))
expected = {key: takes[sound] for key, sound in keys.items()}
expected["materialContact"] = [{"resource": "material-contact.caf"}]
json.dump({"sounds": expected, "beds": beds}, open("expected.json", "w"))
files = {take["resource"] for list_ in expected.values() for take in list_ if "/" in take["resource"]}
bed_files = {bed["resource"] for bed in beds.values()}
Path("summary").write_text(f"{len(files)} one-shot files + {len(bed_files)} bed files + "
                           f"{len(loop_files)} loop files = {len(files | bed_files | loop_files)} files\n")
files |= bed_files | loop_files
Path("files").write_text("".join(f"{name}\n" for name in sorted(files)))
PY

run || fail "the first run failed"
grep -qF -f summary out || fail "the summary line does not count the files"
while read -r name; do
    cmp -s "src/${name#sfx/}" "dest/$name" || fail "$name is not a copy of its source"
done < files
find dest/sfx -type f | sed 's|^dest/||' | sort | cmp -s files - || fail "dest/sfx does not hold exactly the bundled takes"
[ ! -e dest/sfx/old ] || fail "an emptied directory is left"
[ "$(cat dest/spell.caf)" = sfx ] || fail "a file outside sfx/ changed"
[ "$(cat dest/material-contact.caf)" = contact ] || fail "the procedural take changed"
python3 - > out 2>&1 <<'PY' || fail "wrong AudioManifest.json"
import json
manifest = json.load(open("dest/AudioManifest.json"))
expected = json.load(open("expected.json"))
assert list(manifest) == ["version", "assets", "defaults", "music", "sounds", "beds", "loops"], list(manifest)
assert manifest["version"] == 2, manifest["version"]
assert manifest["assets"] == {"materialContact": "material-contact"}, manifest["assets"]
assert manifest["defaults"] == {"spell": "spell"}, manifest["defaults"]
assert manifest["music"] == {}, manifest["music"]
sounds = manifest["sounds"]
assert {key: value["takes"] for key, value in sounds.items()} == expected["sounds"], sounds
for key, value in sounds.items():
    assert 0 < value["gain"] <= 4, (key, value["gain"])
    assert value["retriggerTicks"] == (45 if key.startswith("impact-acid-") or key in {"impact-fire", "impact-lava-water", "impact-rock", "impact-sand", "impact-lava"} else 6 if key in {"goldPickup", "flaskCollect", "flaskPour"} else 4), (key, value["retriggerTicks"])
beds = manifest["beds"]
for key, value in beds.items():
    assert 0 < value.pop("gain") <= 1, key
assert beds == expected["beds"], beds
assert manifest["loops"] == {"impact-fire": {"resource": "sfx/material/fire_1.m4a", "loopStartFrame": 44100,
                                             "loopFrames": 702677, "gain": 1.0}}, manifest["loops"]
PY

listing > first
run || fail "the second run failed"
listing | cmp -s first - || fail "the second run changed the destination"

# A changed early source shows that nothing is written when a later row fails.
printf 'changed\n' >> src/material/explosion_small_1.m4a
cp src/ambience/crystallab.m4a crystallab.m4a
printf 'version https://git-lfs.github.com/spec/v1\noid sha256:0\nsize 1\n' > src/ambience/crystallab.m4a
run && fail "an LFS pointer was accepted"
grep -q 'ambience/crystallab\.m4a is a Git LFS pointer' out || fail "the LFS pointer is not named"
listing | cmp -s first - || fail "a failing run changed the destination"
cp crystallab.m4a src/ambience/crystallab.m4a

cp src/manifest.json manifest.json
python3 - <<'PY'
import json
entries = json.load(open("src/manifest.json"))
for entry in entries:
    if entry["sound"] == "material/ignite":
        entry["qa_pass"] = False
json.dump(entries, open("src/manifest.json", "w"))
PY
run && fail "a row without a passing take was accepted"
grep -q 'impact-fire: no take of material/ignite passed QA' out || fail "the empty row is not named"
listing | cmp -s first - || fail "a failing run changed the destination"
cp manifest.json src/manifest.json

# Take 2 passes QA and must not stand in for take 1.
python3 - <<'PY'
import json
entries = json.load(open("src/manifest.json"))
for entry in entries:
    if entry["sound"] == "material/fire" and entry["take"] == 1:
        entry["qa_pass"] = False
json.dump(entries, open("src/manifest.json", "w"))
PY
run && fail "a loop take that failed QA was accepted"
grep -q 'impact-fire: take 1 of material/fire did not pass QA' out || fail "the failed loop take is not named"
listing | cmp -s first - || fail "a failing run changed the destination"
cp manifest.json src/manifest.json

python3 - <<'PY'
import json
entries = json.load(open("src/manifest.json"))
for entry in entries:
    if entry["sound"] == "material/fire" and entry["take"] == 1:
        entry["loop"] = False
json.dump(entries, open("src/manifest.json", "w"))
PY
run && fail "a loop take without a loop region was accepted"
grep -q 'material/fire_1\.m4a has no loop region' out || fail "the take without a region is not named"
listing | cmp -s first - || fail "a failing run changed the destination"
cp manifest.json src/manifest.json

rm src/wand/cast_bomb_2.m4a
run && fail "a missing take was accepted"
grep -q 'wand/cast_bomb_2\.m4a is missing' out || fail "the missing take is not named"
listing | cmp -s first - || fail "a failing run changed the destination"

echo "bundle-sfx-assets self-test: PASS"
