#!/usr/bin/env python3
"""Generate original synthesized .caf audio assets for Noirpx.

All sounds are synthesized procedurally (no copied game audio).
Usage: python3 generate-audio-assets.py [output_dir]
Output: 44.1 kHz mono float32 .caf files in <output_dir>/Audio/
"""

import math
import struct
import wave
import os
import subprocess
import sys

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


def write_wav(path, samples):
    """Write mono float32 WAV."""
    with wave.open(path, "wb") as w:
        w.setnchannels(CHANNELS)
        w.setsampwidth(4)
        w.setframerate(SAMPLE_RATE)
        frames = b"".join(struct.pack("<f", max(-1.0, min(1.0, s))) for s in samples)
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
    assets["explosion-low"] = (
        sine(60, 0.6, 0.35, decay=0.15) + noise(0.6, 0.15, decay=0.08, seed=1)
    )
    assets["explosion-medium"] = (
        sine(40, 0.8, 0.45, decay=0.2) + noise(0.8, 0.25, decay=0.12, seed=2)
    )
    assets["explosion-high"] = (
        sine(30, 1.0, 0.55, decay=0.25) + noise(1.0, 0.35, decay=0.15, seed=3)
    )

    # --- Spell cast sounds ---
    # Generic spell: ascending arpeggio
    spell = []
    for freq in [520, 660, 880, 1100]:
        spell.extend(sine(freq, 0.08, 0.2, decay=0.05))
    assets["spell"] = spell

    # Fireball spell: crackle + whoosh
    fireball = noise(0.5, 0.3, decay=0.15, seed=7)
    fireball = [s * 0.6 for s in fireball]
    whoosh = sine(150, 0.5, 0.25, decay=0.2)
    fireball = [a + b for a, b in zip(fireball, whoosh)]
    assets["spell-fireball"] = fireball

    # --- Creature sounds ---
    assets["creature-hurt"] = click(220, 0.15, 0.3) + click(180, 0.1, 0.2)
    assets["creature-death"] = (
        sine(150, 0.5, 0.35, decay=0.2) + noise(0.5, 0.2, decay=0.1, seed=5)
    )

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
    # Surface: gentle low drone + subtle noise
    ambient_surface = []
    for freq in [55, 110]:
        ambient_surface.extend(sine(freq, 2.0, 0.08, decay=0.0))
    ambient_surface = [s * 0.5 for s in ambient_surface]
    ambient_surface += noise(2.0, 0.03, seed=9)
    assets["ambient-surface"] = ambient_surface

    # Mine: darker, metallic tones
    ambient_mine = []
    for freq in [40, 80, 160]:
        ambient_mine.extend(sine(freq, 2.0, 0.1, decay=0.0))
    ambient_mine = [s * 0.6 for s in ambient_mine]
    ambient_mine += noise(2.0, 0.04, seed=10)
    assets["ambient-mine"] = ambient_mine

    # Generate all assets
    wav_paths = []
    for name, samples in assets.items():
        wav_path = os.path.join(out_dir, f"{name}.wav")
        caf_path = os.path.join(out_dir, f"{name}.caf")
        write_wav(wav_path, samples)
        wav_paths.append(wav_path)
        if convert_to_caf(wav_path, caf_path):
            size = os.path.getsize(caf_path)
            print(f"OK  {name}.caf  {size} bytes ({size/1024:.1f} KB)")
        else:
            print(f"FAIL {name}.caf")
        # Remove intermediate WAV
        os.remove(wav_path)

    # Total size
    total = sum(
        os.path.getsize(os.path.join(out_dir, f))
        for f in os.listdir(out_dir)
        if f.endswith(".caf")
    )
    print(f"\nTotal .caf size: {total} bytes ({total/1024:.1f} KB, {total/(1024*1024):.2f} MB)")


if __name__ == "__main__":
    main()