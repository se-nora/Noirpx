#!/usr/bin/env python3
"""Verify the generated Noirpx sound effects against the asset table.

The table in generate_audio_assets.py (SFX_ASSETS) is the single source of
expected files, prompts, and lengths. Checks, failing on any deviation:

- Assets/audio/sfx/ holds exactly the table's WAV files. Assets/audio/music/
  holds the project owner's loops and is not checked by this script.
- manifest.json has exactly one entry per table row, with every required field,
  the table's prompt and target duration, and no error entry.
- Each WAV is 16-bit PCM, mono, 16 kHz, its length within 0.1 s of the table's
  duration, its header matching the manifest, and it is not silent.

Exits 0 iff everything passes. Run from the repository root with any Python 3.
"""

import json
import sys
import wave
from array import array
from pathlib import Path

sys.dont_write_bytecode = True  # importing the generator must not leave scripts/__pycache__
sys.path.insert(0, str(Path(__file__).resolve().parent))
from generate_audio_assets import MANIFEST_PATH, SFX_ASSETS, SFX_DIR  # noqa: E402

SAMPLE_RATE = 16000
DURATION_TOLERANCE = 0.1
MIN_PEAK = 0.01  # fraction of full scale; below this the clip counts as silent
REQUIRED_FIELDS = [
    "file", "prompt", "tool", "model", "dtype", "seed", "seed_source", "batch", "top_k",
    "temperature", "cfg_coef", "target_duration", "duration", "sample_rate",
    "channels", "date", "loop_verified",
]


def check_wav(path: Path, target: float, entry: dict) -> list:
    problems = []
    try:
        with wave.open(str(path), "rb") as w:
            channels, width, rate, frames = (w.getnchannels(), w.getsampwidth(),
                                             w.getframerate(), w.getnframes())
            raw = w.readframes(frames)
    except (wave.Error, OSError) as e:
        return [f"unreadable WAV: {e}"]
    duration = frames / rate if rate else 0.0
    if width != 2:
        problems.append(f"{width * 8}-bit, expected 16-bit PCM")
    if channels != 1:
        problems.append(f"{channels} channels, expected mono")
    if rate != SAMPLE_RATE:
        problems.append(f"{rate} Hz, expected {SAMPLE_RATE} Hz")
    if abs(duration - target) > DURATION_TOLERANCE:
        problems.append(f"{duration:.2f}s, expected {target:.2f}s")
    if abs(entry.get("duration", -1) - duration) > 0.01:
        problems.append(f"manifest duration {entry.get('duration')} != header {duration:.2f}")
    if entry.get("sample_rate") != rate or entry.get("channels") != channels:
        problems.append("manifest sample_rate/channels differ from header")
    if width == 2 and frames:
        samples = array("h", raw)
        peak = max(abs(min(samples)), abs(max(samples))) / 32768
        if peak < MIN_PEAK:
            problems.append(f"silent (peak {peak:.4f})")
    return problems


def main() -> int:
    failures = []
    expected = {name: (prompt, duration) for name, prompt, duration in SFX_ASSETS}

    present = {p.name for p in SFX_DIR.glob("*.wav")} if SFX_DIR.exists() else set()
    for name in sorted(present - expected.keys()):
        failures.append(f"unexpected file sfx/{name}")

    if not MANIFEST_PATH.exists():
        failures.append(f"{MANIFEST_PATH} missing")
        manifest = []
    else:
        manifest = json.loads(MANIFEST_PATH.read_text())
    entries = {}
    for entry in manifest:
        if entry.get("file") in entries:
            failures.append(f"duplicate manifest entry {entry.get('file')}")
        entries[entry.get("file")] = entry
    for rel in sorted(set(entries) - {f"sfx/{n}" for n in expected}):
        failures.append(f"manifest entry for unknown file {rel}")

    for name, (prompt, duration) in expected.items():
        rel = f"sfx/{name}"
        problems = []
        entry = entries.get(rel)
        if entry is None:
            problems.append("no manifest entry")
            entry = {}
        else:
            problems += [f"manifest missing {f}" for f in REQUIRED_FIELDS if f not in entry]
            if "error" in entry:
                problems.append(f"manifest error: {entry['error']}")
            if entry.get("prompt") != prompt:
                problems.append(f"manifest prompt {entry.get('prompt')!r} != table {prompt!r}")
            if entry.get("target_duration") != duration:
                problems.append(f"manifest target_duration {entry.get('target_duration')} != table {duration}")
        if name not in present:
            problems.append("WAV missing")
        else:
            problems += check_wav(SFX_DIR / name, duration, entry)
        status = "FAIL" if problems else "PASS"
        print(f"{status}  {rel}" + (f"  ({'; '.join(problems)})" if problems else ""))
        failures += [f"{rel}: {p}" for p in problems]

    print()
    if failures:
        print(f"{len(failures)} problem(s):")
        for failure in failures:
            print(f"  - {failure}")
        return 1
    print(f"ALL {len(expected)} SFX PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
