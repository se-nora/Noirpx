#!/usr/bin/env python3
"""Generate original synthesized .caf audio assets for Noirpx.

All sounds are synthesized procedurally (no copied game audio).
Usage: python3 generate-audio-assets.py [output_dir]
Output: 44.1 kHz mono float32 .caf files written directly to <output_dir>
"""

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


def noise(duration, amplitude=0.2, decay=0.0, seed=42):
    """White noise with optional decay."""
    import random
    random.seed(seed)
    n = int(SAMPLE_RATE * duration)
    samples = []
    for i in range(n):
        t = i / SAMPLE_RATE
        env = amplitude
        if decay > 0:
            env *= math.exp(-t / decay)
        samples.append(env * (random.random() * 2.0 - 1.0))
    return samples


def click(freq, duration, amplitude=0.3):
    """Short sine burst (click)."""
    return sine(freq, duration, amplitude, decay=0.02)


def mix(layers):
    """Element-wise sum of equal-length sample lists."""
    if not layers:
        return []
    n = len(layers[0])
    for layer in layers:
        if len(layer) != n:
            raise ValueError("All layers must have same length for mixing")
    return [sum(layer[i] for layer in layers) for i in range(n)]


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


def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else "AppleHost/Resources/Audio"
    os.makedirs(out_dir, exist_ok=True)

    assets = {}

    # --- Explosion one-shots (low / medium / high power) ---
    assets["explosion-low"] = mix([
        sine(60, 0.6, 0.35, decay=0.15),
        noise(0.6, 0.15, decay=0.08, seed=1)
    ])
    assets["explosion-medium"] = mix([
        sine(40, 0.8, 0.45, decay=0.2),
        noise(0.8, 0.25, decay=0.12, seed=2)
    ])
    assets["explosion-high"] = mix([
        sine(30, 1.0, 0.55, decay=0.25),
        noise(1.0, 0.35, decay=0.15, seed=3)
    ])

    # --- Spell cast sounds ---
    # Generic spell: ascending arpeggio (sequential, unchanged)
    spell = []
    for freq in [520, 660, 880, 1100]:
        spell.extend(sine(freq, 0.08, 0.2, decay=0.05))
    assets["spell"] = spell

    # Fireball spell: crackle + whoosh (already mixed, unchanged)
    fireball = noise(0.5, 0.3, decay=0.15, seed=7)
    fireball = [s * 0.6 for s in fireball]
    whoosh = sine(150, 0.5, 0.25, decay=0.2)
    fireball = [a + b for a, b in zip(fireball, whoosh)]
    assets["spell-fireball"] = fireball

    # --- Creature sounds ---
    # Hurt: two clicks sequential (unchanged)
    assets["creature-hurt"] = click(220, 0.15, 0.3) + click(180, 0.1, 0.2)
    # Death: tone + noise simultaneous (mixed)
    assets["creature-death"] = mix([
        sine(150, 0.5, 0.35, decay=0.2),
        noise(0.5, 0.2, decay=0.1, seed=5)
    ])

    # --- Material contact ---
    assets["material-contact"] = click(1000, 0.03, 0.2) + click(800, 0.02, 0.15)
    assets["water-splash"] = noise(0.3, 0.25, decay=0.08, seed=6)
    assets["fire-crackle"] = noise(0.4, 0.2, decay=0.05, seed=8)

    # --- Material pair impact sounds (14 unique pairs + 17 fallbacks = 31 placeholders) ---
    # 14 Unique Priority Pairs (algorithmic ordering by assetName)
    assets["impact-rock-water"] = [0.0] * int(SAMPLE_RATE * 0.1)  # 100ms silence
    assets["impact-fire-oil"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-acid-sand"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-lava-water"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-blood-rock"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-rock-slime"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-rock-steam"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-fire-gunpowder"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-magicLiquid-rock"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-fire-pitch"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-fire-ice"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-gold-rock"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-rock-sanctuaryWall"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-acid-rock"] = [0.0] * int(SAMPLE_RATE * 0.1)

    # 17 Material Fallbacks (one per non-empty material)
    assets["impact-rock"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-sand"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-water"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-fire"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-pitch"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-oil"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-steam"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-lava"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-acid"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-blood"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-slime"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-ice"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-gunpowder"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-gold"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-magicLiquid"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-sanctuaryWall"] = [0.0] * int(SAMPLE_RATE * 0.1)
    assets["impact-crystal"] = [0.0] * int(SAMPLE_RATE * 0.1)

    # --- Ambient beds (loopable) ---
    # Surface: gentle low drone + subtle noise (mixed)
    ambient_surface = mix([
        mix([sine(f, 2.0, 0.08, decay=0.0) for f in [55, 110]]),  # sum of sines via mix
        noise(2.0, 0.03, seed=9)
    ])
    ambient_surface = [s * 0.5 for s in ambient_surface]
    assets["ambient-surface"] = ambient_surface

    # Mine: darker, metallic tones (mixed)
    ambient_mine = mix([
        mix([sine(f, 2.0, 0.1, decay=0.0) for f in [40, 80, 160]]),  # sum of sines via mix
        noise(2.0, 0.04, seed=10)
    ])
    ambient_mine = [s * 0.6 for s in ambient_mine]
    assets["ambient-mine"] = ambient_mine

    # The 12 target assets that go into the bundle
    target_assets = [
        "explosion-low", "explosion-medium", "explosion-high",
        "spell", "spell-fireball",
        "creature-hurt", "creature-death",
        "material-contact", "water-splash", "fire-crackle",
        "ambient-surface", "ambient-mine"
    ]

    # Generate into a temp directory, then copy only the 12 target .caf files
    temp_dir = tempfile.mkdtemp(prefix="noirpx-audio-")
    any_failed = False

    try:
        for name, samples in assets.items():
            wav_path = os.path.join(temp_dir, f"{name}.wav")
            caf_path = os.path.join(temp_dir, f"{name}.caf")
            write_wav(wav_path, samples)
            if convert_to_caf(wav_path, caf_path):
                size = os.path.getsize(caf_path)
                print(f"OK  {name}.caf  {size} bytes ({size/1024:.1f} KB)")
                # Copy target assets to output directory
                if name in target_assets:
                    dest = os.path.join(out_dir, f"{name}.caf")
                    shutil.copy2(caf_path, dest)
            else:
                print(f"FAIL {name}.caf")
                any_failed = True
            # Remove intermediate WAV
            os.remove(wav_path)

        # Total size of target assets in output directory
        total = sum(
            os.path.getsize(os.path.join(out_dir, f))
            for f in os.listdir(out_dir)
            if f.endswith(".caf") and f[:-4] in target_assets
        )
        print(f"\nTotal .caf size (12 target assets): {total} bytes ({total/1024:.1f} KB, {total/(1024*1024):.2f} MB)")

    finally:
        # Clean up temp directory
        shutil.rmtree(temp_dir, ignore_errors=True)

    if any_failed:
        sys.exit(1)


if __name__ == "__main__":
    main()