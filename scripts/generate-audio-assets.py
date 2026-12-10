#!/usr/bin/env python3
"""Generate the original synthesized .caf audio asset for Noirpx.

material-contact.caf, a 44.1 kHz mono float32 click pair, is synthesized
procedurally (no copied game audio).

Usage: python3 generate-audio-assets.py [output_dir] [--verify] [--list]

- No flag: write material-contact.caf into output_dir.
- --verify: generate into a temporary directory and compare the CAF `data`
  chunk bytes against output_dir; exit 1 on any difference.
- --list: print the bundle file names this script owns, one per line
  (scripts/check-bundle-audio-origin.py reads it), and write nothing.

The default output_dir is AppleHost/Resources/Audio in the repository that
contains this script.
"""

import argparse
import math
import struct
import wave
import os
import subprocess
import sys
import tempfile
import shutil

SAMPLE_RATE = 44100
CHANNELS = 1

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
DEFAULT_OUT_DIR = os.path.join(os.path.dirname(SCRIPT_DIR), "AppleHost", "Resources", "Audio")

TARGET = "material-contact.caf"


def sine(freq, duration, amplitude=0.3, decay=0.0):
    """Sine wave with optional exponential decay."""
    n = int(SAMPLE_RATE * duration)
    samples = []
    for i in range(n):
        t = i / SAMPLE_RATE
        env = amplitude
        if decay > 0:
            env *= math.exp(-t / decay)
        samples.append(env * math.sin(2.0 * math.pi * freq * t))
    return samples


def click(freq, duration, amplitude=0.3):
    """Short sine burst (click)."""
    return sine(freq, duration, amplitude, decay=0.02)


def write_wav(path, samples):
    """Write mono int16 PCM WAV for afconvert."""
    with wave.open(path, "wb") as w:
        w.setnchannels(CHANNELS)
        w.setsampwidth(2)  # int16 = 2 bytes
        w.setframerate(SAMPLE_RATE)
        # Scale float [-1,1] to int16 [-32768,32767], clamp, pack little-endian
        frames = b"".join(
            struct.pack("<h", int(max(-32768, min(32767, round(s * 32767.0)))))
            for s in samples
        )
        w.writeframes(frames)


def convert_to_caf(wav_path, caf_path):
    """Convert WAV to CAF using afconvert."""
    result = subprocess.run(
        ["afconvert", "-d", "LEF32@44100", "-f", "caff", "-o", caf_path, wav_path],
        capture_output=True, text=True,
    )
    if result.returncode != 0:
        print(f"afconvert failed for {wav_path}: {result.stderr}", file=sys.stderr)
        return False
    return True


def generate(out_dir):
    """Write material-contact.caf to out_dir. Returns False on failure."""
    staging = tempfile.mkdtemp(prefix="noirpx-audio-")
    try:
        wav_path = os.path.join(staging, "material-contact.wav")
        caf_path = os.path.join(staging, TARGET)
        write_wav(wav_path, click(1000, 0.03, 0.2) + click(800, 0.02, 0.15))
        if not convert_to_caf(wav_path, caf_path):
            print(f"FAIL {TARGET}")
            return False
        size = os.path.getsize(caf_path)
        shutil.copy2(caf_path, os.path.join(out_dir, TARGET))
        print(f"OK  {TARGET}  {size} bytes ({size/1024:.1f} KB)")
    finally:
        shutil.rmtree(staging, ignore_errors=True)
    return True


def read_caf_data(path):
    """Return the data payload bytes after the edit count of a CAF file."""
    with open(path, "rb") as f:
        blob = f.read()
    if len(blob) < 8 or blob[0:4] != b"caff":
        raise ValueError(f"{path}: not a CAF file")
    offset = 8
    while offset + 12 <= len(blob):
        chunk_type = blob[offset:offset + 4]
        (size,) = struct.unpack(">q", blob[offset + 4:offset + 12])
        start = offset + 12
        end = len(blob) if size == -1 else start + size
        if chunk_type == b"data":
            return blob[start + 4:end]
        offset = end
    raise ValueError(f"{path}: no data chunk")


def verify(out_dir):
    """Regenerate into a temp dir and compare CAF data bytes with out_dir. Returns True on a match."""
    existing = os.path.join(out_dir, TARGET)
    if not os.path.exists(existing):
        print(f"MISMATCH {TARGET}: missing in {out_dir}")
        return False
    scratch = tempfile.mkdtemp(prefix="noirpx-audio-verify-")
    try:
        if not generate(scratch):
            return False
        fresh_data = read_caf_data(os.path.join(scratch, TARGET))
        existing_data = read_caf_data(existing)
    finally:
        shutil.rmtree(scratch, ignore_errors=True)
    if fresh_data != existing_data:
        first = next(
            (i for i, (a, b) in enumerate(zip(fresh_data, existing_data)) if a != b),
            min(len(fresh_data), len(existing_data)),
        )
        print(f"MISMATCH {TARGET}: generated {len(fresh_data)} data bytes, "
              f"existing {len(existing_data)}, first difference at byte {first}")
        return False
    print(f"verify: {TARGET} matches")
    return True


def main():
    parser = argparse.ArgumentParser(description="Generate the Noirpx synthesized .caf audio asset.")
    parser.add_argument("out_dir", nargs="?", default=DEFAULT_OUT_DIR)
    parser.add_argument("--verify", action="store_true",
                        help="regenerate into a temp dir and compare CAF data bytes with out_dir")
    parser.add_argument("--list", action="store_true",
                        help="print the bundle file names this script owns and exit")
    args = parser.parse_args()

    if args.list:
        print(TARGET)
        return

    if args.verify:
        sys.exit(0 if verify(args.out_dir) else 1)

    os.makedirs(args.out_dir, exist_ok=True)
    if not generate(args.out_dir):
        sys.exit(1)


if __name__ == "__main__":
    main()
