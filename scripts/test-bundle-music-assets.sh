#!/bin/sh
# Self-test of scripts/bundle-music-assets.sh on small fake sources in a
# temporary directory. The expected table is spelled out here, independently of
# the script's.
set -eu

bundle="$(cd "$(dirname "$0")" && pwd)/bundle-music-assets.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"

fail() { echo "FAIL: $*" >&2; [ ! -f out ] || cat out >&2; exit 1; }
listing() { (cd dest && shasum -a 256 -- *); }
run() { sh "$bundle" --source src --dest dest > out 2>&1; }

for biome in surface mine coal flooded frozen fungal ember crystallab; do
    printf '%s\n' \
        "biome/$biome/explore_a music-$biome-base" \
        "biome/$biome/combat music-$biome-layer1" \
        "biome/$biome/explore_b music-$biome-base-b"
done > table
cat >> table <<'EOF'
title/main_theme music-title-a
title/nocturne music-title-b
loading/descent_hum music-loading
sandbox/workshop_a music-sandbox-a
sandbox/workshop_b music-sandbox-b
run_summary/aftermath music-summary-a
run_summary/elegy music-summary-b
sanctuary/hearth music-hearth
state/low_health music-state-low-health
EOF

cat > stingers <<'EOF'
sting/run_start music-sting-run-start
sting/level_complete music-sting-level-complete
sting/perk_taken music-sting-perk-taken
sting/new_best music-sting-new-best
sting/death music-sting-death
EOF

while read -r key asset; do
    mkdir -p "src/$(dirname "$key")"
    printf 'loop of %s\n' "$key" > "src/$key.m4a"
done < table
while read -r key asset; do
    mkdir -p "src/$(dirname "$key")"
    printf 'one-shot of %s\n' "$key" > "src/$key.m4a"
done < stingers

# Every track gets its own region, so a swapped row shows.
python3 - <<'PY'
import json
rows = [line.split() for line in open("table")]
entries = [{"file": f"{key}.m4a", "loop": True, "loop_start_frame": 100 + i, "loop_frames": 1000 + i}
           for i, (key, _) in enumerate(rows)]
stingers = [line.split() for line in open("stingers")]
entries += [{"file": f"{key}.m4a", "loop": False, "loop_start_frame": None, "loop_frames": None}
            for key, _ in stingers]
entries.append({"file": "sting/boss_defeated.m4a", "loop": False})
json.dump(entries, open("src/manifest.json", "w"))
json.dump({asset: {"source": key} for key, asset in stingers}, open("expected-stingers.json", "w"))
json.dump({asset: {"source": key, "loopStartFrame": 100 + i, "loopFrames": 1000 + i}
           for i, (key, asset) in enumerate(rows)}, open("expected-music.json", "w"))
PY

mkdir dest
printf 'sfx\n' > dest/spell.caf
printf 'old\n' > dest/music-surface-base.caf
printf 'stale\n' > dest/music-stale.m4a
cat > dest/AudioManifest.json <<'EOF'
{
  "version": 3,
  "sounds": {
    "spellCast": {"gain": 1.0, "retriggerTicks": 4, "takes": [{"resource": "spell.caf"}]}
  },
  "beds": {
    "ambientBed-surface": {"resource": "sfx/ambience/surface.m4a", "loopStartFrame": 1, "loopFrames": 2, "gain": 0.5}
  },
  "music": {
    "music-stale": {"source": "stale", "loopStartFrame": 0, "loopFrames": 1}
  }
}
EOF
cp dest/AudioManifest.json manifest-before.json

run || fail "the first run failed"
while read -r key asset; do
    cmp -s "src/$key.m4a" "dest/$asset.m4a" || fail "$asset.m4a is not a copy of $key.m4a"
done < table
while read -r key asset; do
    cmp -s "src/$key.m4a" "dest/$asset.m4a" || fail "$asset.m4a is not a copy of $key.m4a"
done < stingers
count="$(find dest -name 'music-*.m4a' | wc -l | tr -d ' ')"
[ "$count" = 38 ] || fail "$count music-*.m4a files, expected 38"
[ -z "$(find dest -name 'music-*.caf')" ] || fail "a music-*.caf is left"
[ "$(cat dest/spell.caf)" = sfx ] || fail "a non-music asset changed"
python3 - > out 2>&1 <<'PY' || fail "wrong AudioManifest.json"
import json
before = json.load(open("manifest-before.json"))
manifest = json.load(open("dest/AudioManifest.json"))
assert list(manifest) == ["version", "sounds", "beds", "music", "stingers"], list(manifest)
assert manifest["version"] == 3, manifest["version"]
assert manifest["sounds"] == before["sounds"], manifest["sounds"]
assert manifest["beds"] == before["beds"], manifest["beds"]
assert manifest["music"] == json.load(open("expected-music.json")), manifest["music"]
assert manifest["stingers"] == json.load(open("expected-stingers.json")), manifest["stingers"]
PY

listing > first
run || fail "the second run failed"
listing | cmp -s first - || fail "the second run changed the destination"

# A changed first source shows that nothing is written when a later row fails.
printf 'changed\n' >> src/biome/surface/explore_a.m4a
cp src/sanctuary/hearth.m4a hearth.m4a
printf 'version https://git-lfs.github.com/spec/v1\noid sha256:0\nsize 1\n' > src/sanctuary/hearth.m4a
run && fail "an LFS pointer was accepted"
grep -q 'sanctuary/hearth\.m4a is a Git LFS pointer' out || fail "the LFS pointer is not named"
listing | cmp -s first - || fail "a failing run changed the destination"
cp hearth.m4a src/sanctuary/hearth.m4a

cp src/manifest.json manifest-good.json
sed 's/{"file": "sting\/perk_taken.m4a", "loop": false/{"file": "sting\/perk_taken.m4a", "loop": true/' manifest-good.json > src/manifest.json
cmp -s manifest-good.json src/manifest.json && fail "the looping stinger fixture was not made"
run && fail "a looping stinger was accepted"
grep -q 'sting/perk_taken\.m4a is not a one-shot (loop:false, no loop region) in src/manifest\.json' out || fail "the looping stinger is not named"
listing | cmp -s first - || fail "a failing run changed the destination"
cp manifest-good.json src/manifest.json

mv src/sting/new_best.m4a new_best.m4a
run && fail "a missing stinger source was accepted"
grep -q 'src/sting/new_best\.m4a is missing' out || fail "the missing stinger is not named"
listing | cmp -s first - || fail "a failing run changed the destination"
mv new_best.m4a src/sting/new_best.m4a

sed 's/"loop_frames": 1000}/"loop_frames": null}/' src/manifest.json > manifest.json
cp manifest.json src/manifest.json
run && fail "a missing loop region was accepted"
grep -q 'biome/surface/explore_a\.m4a has no loop region' out || fail "the missing region is not named"
listing | cmp -s first - || fail "a failing run changed the destination"

echo "bundle-music-assets self-test: PASS"
