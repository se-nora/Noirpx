#!/bin/sh
# Self-test of scripts/check-bundle-audio-origin.py on a fake repository and
# fake bundles in a temporary directory.
set -eu

check="$(cd "$(dirname "$0")" && pwd)/check-bundle-audio-origin.py"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"

fail() { echo "FAIL: $*" >&2; [ ! -f out ] || cat out >&2; exit 1; }
run() { python3 "$check" "$1" --repo repo > out 2>&1; }
# Plants or alters one file in a copy of the good bundle and expects it named.
reject() {
    run bad && fail "$1 was accepted"
    grep -q "audio of unknown origin: .*$1\$" out || fail "$1 is not named"
    rm -rf bad
    cp -R bundle bad
}

mkdir -p repo/scripts repo/Assets/audio/sfx/wand repo/Assets/audio/music/title
printf 'take 1\n' > repo/Assets/audio/sfx/wand/cast_1.m4a
printf 'rejected\n' > repo/Assets/audio/sfx/wand/cast_2.m4a
printf 'theme\n' > repo/Assets/audio/music/title/theme.m4a
printf 'unlisted\n' > repo/Assets/audio/music/title/other.m4a
mkdir repo/Assets/audio/music/sting
printf 'sting\n' > repo/Assets/audio/music/sting/x.m4a
cat > repo/Assets/audio/sfx/manifest.json <<'EOF'
[{"file": "wand/cast_1.m4a", "qa_pass": true}, {"file": "wand/cast_2.m4a", "qa_pass": false}]
EOF
cat > repo/Assets/audio/music/manifest.json <<'EOF'
[{"file": "title/theme.m4a"}, {"file": "sting/x.m4a"}]
EOF
cat > repo/scripts/generate-audio-assets.py <<'EOF'
import sys
assert sys.argv[1:] == ["--list"], sys.argv
print("click.caf")
EOF

# The mac layout; the iOS layout is flat.
resources=bundle/Contents/Resources
mkdir -p "$resources/sfx/wand"
cat > "$resources/AudioManifest.json" <<'EOF'
{"music": {"music-title-a": {"source": "title/theme"}, "music-title-b": {"source": "title/other"}},
 "stingers": {"music-sting-x": {"source": "sting/x"}}}
EOF
cp repo/Assets/audio/sfx/wand/cast_1.m4a "$resources/sfx/wand/"
cp repo/Assets/audio/music/title/theme.m4a "$resources/music-title-a.m4a"
cp repo/Assets/audio/music/sting/x.m4a "$resources/music-sting-x.m4a"
printf 'click\n' > "$resources/click.caf"
mkdir flat
cp -R "$resources/." flat/

run bundle || fail "the good bundle failed"
grep -q '4 files, all of known origin' out || fail "the good bundle was not counted"
run flat || fail "the good flat bundle failed"

bad_resources=bad/Contents/Resources
cp -R bundle bad
printf 'evil\n' > "$bad_resources/evil.m4a"
reject evil.m4a
printf 'x' >> "$bad_resources/sfx/wand/cast_1.m4a"
reject sfx/wand/cast_1.m4a
cp repo/Assets/audio/sfx/wand/cast_2.m4a "$bad_resources/sfx/wand/"
reject sfx/wand/cast_2.m4a
printf 'x' >> "$bad_resources/music-title-a.m4a"
reject music-title-a.m4a
cp repo/Assets/audio/music/title/other.m4a "$bad_resources/music-title-b.m4a"
reject music-title-b.m4a
printf 'x' >> "$bad_resources/music-sting-x.m4a"
reject music-sting-x.m4a
printf 'evil\n' > "$bad_resources/sfx/evil.WAV"
reject sfx/evil.WAV
printf 'evil\n' > bad/Contents/evil.aiff
reject evil.aiff

rm "$bad_resources/AudioManifest.json"
run bad && fail "a bundle without AudioManifest.json was accepted"

echo "check-bundle-audio-origin self-test: PASS"
