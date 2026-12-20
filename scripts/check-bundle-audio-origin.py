#!/usr/bin/env python3
"""Fail if a bundle holds an audio file of unknown origin (docs/audio-licences.md).

Usage: check-bundle-audio-origin.py <app-or-resource-dir> --repo <repository>

Every audio file under the directory must be, relative to the directory that
holds AudioManifest.json, one of:

- sfx/<take>: byte-equal to Assets/audio/sfx/<take>, a take that passed QA;
- music-*.m4a: byte-equal to the Assets/audio/music track AudioManifest.json
  names as its source (in its music or stingers section), listed in that
  folder's manifest;
- a procedural file listed by scripts/generate-audio-assets.py --list.
"""

import argparse
import filecmp
import json
import subprocess
import sys
from pathlib import Path

AUDIO_SUFFIXES = {".m4a", ".caf", ".wav", ".mp3"}


def fail(messages):
    for message in messages:
        print(f"error: {message}", file=sys.stderr)
    sys.exit(1)


def load_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as error:
        fail([f"cannot read {path}: {error}"])


def main():
    parser = argparse.ArgumentParser(description="Check the origin of every bundled audio file.")
    parser.add_argument("bundle", type=Path)
    parser.add_argument("--repo", type=Path, required=True)
    args = parser.parse_args()

    manifests = sorted(args.bundle.rglob("AudioManifest.json"))
    if len(manifests) != 1:
        fail([f"expected one AudioManifest.json under {args.bundle}, found {len(manifests)}"])
    resources = manifests[0].parent
    manifest = load_json(manifests[0])
    bundled_music = {**manifest.get("music", {}), **manifest.get("stingers", {})}

    sfx_source = args.repo / "Assets" / "audio" / "sfx"
    music_source = args.repo / "Assets" / "audio" / "music"
    sfx_takes = {entry["file"] for entry in load_json(sfx_source / "manifest.json") if entry.get("qa_pass") is True}
    music_tracks = {entry["file"] for entry in load_json(music_source / "manifest.json")}
    generator = args.repo / "scripts" / "generate-audio-assets.py"
    listing = subprocess.run([sys.executable, str(generator), "--list"], capture_output=True, text=True)
    if listing.returncode != 0:
        fail([f"{generator} --list failed: {listing.stderr.strip()}"])
    procedural = set(listing.stdout.split())

    def known(path):
        if not path.is_relative_to(resources):
            return False
        name = path.relative_to(resources).as_posix()
        if name.startswith("sfx/"):
            take = name[len("sfx/"):]
            return take in sfx_takes and same(path, sfx_source / take)
        if name.startswith("music-") and path.suffix == ".m4a":
            source = f"{bundled_music.get(path.stem, {}).get('source')}.m4a"
            return source in music_tracks and same(path, music_source / source)
        return name in procedural

    def same(path, original):
        return original.is_file() and filecmp.cmp(path, original, shallow=False)

    audio = sorted(
        path for path in args.bundle.rglob("*")
        if path.is_file() and (path.suffix.lower() in AUDIO_SUFFIXES or path.suffix.lower().startswith(".aif"))
    )
    if not audio:
        fail([f"no audio file under {args.bundle}"])
    unknown = [path for path in audio if not known(path)]
    if unknown:
        fail([f"audio of unknown origin: {path}" for path in unknown])
    print(f"bundle audio origin: {len(audio)} files, all of known origin")


if __name__ == "__main__":
    main()
