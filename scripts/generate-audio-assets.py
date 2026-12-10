#!/usr/bin/env python3
"""Generate original synthesized .caf audio assets for Noirpx.

All sounds are synthesized procedurally (no copied game audio).

Usage: python3 generate-audio-assets.py [output_dir] [--creature-vocals] [--verify] [--list]

- No flag: the legacy assets (explosions, spells, generic creature sounds,
  material contact, ambient beds) as 44.1 kHz mono float32 .caf, then the 42
  per-species creature vocals as 44.1 kHz mono int16 .caf.
- --creature-vocals: only the 42 per-species creature vocals.
- --verify: generate into a temporary directory and compare the CAF `data`
  chunk bytes against output_dir; exit 1 on any difference.
- --list: print the bundle file names this script owns, one per line
  (scripts/check-bundle-audio-origin.py reads it), and write nothing.

The default output_dir is AppleHost/Resources/Audio in the repository that
contains this script.
"""

import argparse
import math
import random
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

# The legacy assets that go into the bundle.
LEGACY_TARGETS = [
    "explosion-low", "explosion-medium", "explosion-high",
    "spell", "spell-fireball",
    "creature-hurt", "creature-death",
    "material-contact", "water-splash", "fire-crackle",
    "ambient-surface", "ambient-mine"
]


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


def convert_to_caf_int16(wav_path, caf_path):
    """Convert WAV to little-endian int16 CAF using afconvert."""
    result = subprocess.run(
        ["afconvert", "-d", "LEI16@44100", "-f", "caff", "-o", caf_path, wav_path],
        capture_output=True, text=True,
    )
    if result.returncode != 0:
        print(f"afconvert failed for {wav_path}: {result.stderr}", file=sys.stderr)
        return False
    return True


def generate_legacy_assets(out_dir):
    """Write the legacy float32 target assets to out_dir. Returns False on failure."""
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

    # Generate into a temp directory, then copy only the target .caf files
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
                if name in LEGACY_TARGETS:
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
            if f.endswith(".caf") and f[:-4] in LEGACY_TARGETS
        )
        print(f"\nTotal .caf size ({len(LEGACY_TARGETS)} target assets): {total} bytes ({total/1024:.1f} KB, {total/(1024*1024):.2f} MB)")

    finally:
        # Clean up temp directory
        shutil.rmtree(temp_dir, ignore_errors=True)

    return not any_failed


# --- Per-species creature vocals ---

# Species ids in speciesCatalog order (catalogIndex 0..20).
VOCAL_SPECIES = [
    "crawler", "basher", "scuttler", "bounder", "skitter", "emberwing",
    "slimeskimmer", "crystalstalker", "spitling", "chargeshade", "burstback",
    "turretmoth", "healmender", "cowardmite", "suicidegrub", "smallworm",
    "largeworm", "broodmaw", "broodmite", "splitwing", "splitling",
]

# Timbre families: (name, members in slot order, hurt f0 in Hz, wave, noise amount).
# Family hurt f0 follows the chain 260 * 1.4^k.
VOCAL_FAMILIES = [
    ("burrower", ["smallworm", "largeworm"], 260.0 * 1.4 ** 0, "triangle", 0.10),
    ("armored", ["basher", "crystalstalker", "turretmoth"], 260.0 * 1.4 ** 1, "square", 0.08),
    ("swimmer", ["slimeskimmer"], 260.0 * 1.4 ** 2, "triangle", 0.08),
    ("ground-fleshy", ["crawler", "scuttler", "broodmaw", "broodmite"], 260.0 * 1.4 ** 3, "triangle", 0.08),
    ("hopper", ["bounder", "skitter"], 260.0 * 1.4 ** 4, "triangle", 0.08),
    ("ground-soft", ["chargeshade", "cowardmite", "suicidegrub", "splitling"], 260.0 * 1.4 ** 5, "sine", 0.08),
    ("flyer", ["spitling", "burstback", "healmender", "splitwing"], 260.0 * 1.4 ** 6, "sine", 0.08),
    ("elemental", ["emberwing"], 260.0 * 1.4 ** 7, "sine", 0.35),
]

SLOT_FREQ_MULTIPLIERS = [1.00, 1.02, 0.98, 1.01]
HURT_WINDOW = (0.08, 0.25)
DEATH_WINDOW = (0.25, 0.60)
VOCAL_PEAK = 0.6
VOCAL_ATTACK_SAMPLES = int(round(0.002 * SAMPLE_RATE))
VOCAL_RELEASE_SAMPLES = int(round(0.004 * SAMPLE_RATE))
VOCAL_MAX_HARMONIC = 15
VOCAL_TOTAL_BYTES_LIMIT = 2_097_152


def vocal_file_name(species_id, event):
    return f"creature-{species_id}-{event}.caf"


def vocal_file_names():
    return [vocal_file_name(s, e) for s in VOCAL_SPECIES for e in ("hurt", "death")]


def vocal_recipes():
    """One recipe per output file, in catalog order, hurt before death."""
    family_of = {}
    for name, members, f0, wave_name, noise_amount in VOCAL_FAMILIES:
        for slot, species_id in enumerate(members):
            family_of[species_id] = (name, slot, f0, wave_name, noise_amount)
    recipes = []
    for catalog_index, species_id in enumerate(VOCAL_SPECIES):
        family, slot, family_f0, wave_name, noise_amount = family_of[species_id]
        m = SLOT_FREQ_MULTIPLIERS[slot]
        for is_death, event in ((0, "hurt"), (1, "death")):
            if is_death:
                duration = 0.28 * 1.25 ** slot
                f0 = 0.7 * family_f0 * m
            else:
                duration = 0.09 * 1.33 ** slot
                f0 = family_f0 * m
            recipes.append({
                "species": species_id,
                "event": event,
                "family": family,
                "duration": duration,
                "f0": f0,
                "wave": wave_name,
                "noise": noise_amount,
                "seed": 1000 + 2 * catalog_index + is_death,
            })
    return recipes


def vocal_samples(recipe):
    """Band-limited tone plus seeded noise under an attack/decay/release envelope, peak 0.6."""
    n = int(round(SAMPLE_RATE * recipe["duration"]))
    f0 = recipe["f0"]
    nyquist = SAMPLE_RATE / 2.0
    if recipe["wave"] == "sine":
        partials = [(1, 1.0)]
    elif recipe["wave"] == "square":
        partials = [(h, 1.0 / h) for h in range(1, VOCAL_MAX_HARMONIC + 1, 2) if f0 * h < nyquist]
    else:  # triangle
        partials = [
            (h, (1.0 if (h // 2) % 2 == 0 else -1.0) / (h * h))
            for h in range(1, VOCAL_MAX_HARMONIC + 1, 2) if f0 * h < nyquist
        ]
    rng = random.Random(recipe["seed"])
    tau = 0.35 * recipe["duration"]
    noise_amount = recipe["noise"]
    samples = []
    for i in range(n):
        t = i / SAMPLE_RATE
        x = 2.0 * math.pi * f0 * t
        tone = sum(a * math.sin(h * x) for h, a in partials)
        env = min(1.0, i / VOCAL_ATTACK_SAMPLES) * math.exp(-t / tau)
        env *= min(1.0, (n - 1 - i) / VOCAL_RELEASE_SAMPLES)
        samples.append(env * (tone + noise_amount * (rng.random() * 2.0 - 1.0)))
    peak = max(abs(s) for s in samples)
    scale = VOCAL_PEAK / peak
    return [s * scale for s in samples]


def read_caf(path):
    """Return (desc fields dict, data payload bytes after the edit count) of a CAF file."""
    with open(path, "rb") as f:
        blob = f.read()
    if len(blob) < 8 or blob[0:4] != b"caff":
        raise ValueError(f"{path}: not a CAF file")
    offset = 8
    desc = None
    data = None
    while offset + 12 <= len(blob):
        chunk_type = blob[offset:offset + 4]
        (size,) = struct.unpack(">q", blob[offset + 4:offset + 12])
        start = offset + 12
        end = len(blob) if size == -1 else start + size
        payload = blob[start:end]
        if chunk_type == b"desc":
            rate, fmt, flags, bpp, fpp, ch, bits = struct.unpack(">d4sIIIII", payload[:32])
            desc = {"rate": rate, "format": fmt, "flags": flags, "channels": ch, "bits": bits}
        elif chunk_type == b"data":
            data = payload[4:]
        offset = end
    if data is None:
        raise ValueError(f"{path}: no data chunk")
    return desc, data


def check_vocal_caf(path, recipe):
    """Validate one generated vocal CAF; return (error or None, frames, peak, rms)."""
    desc, data = read_caf(path)
    if desc is None:
        return "no desc chunk", 0, 0.0, 0.0
    if (desc["format"] != b"lpcm" or desc["channels"] != 1 or desc["bits"] != 16
            or desc["rate"] != SAMPLE_RATE or not desc["flags"] & 2):
        return f"unexpected format {desc}", 0, 0.0, 0.0
    frames = len(data) // 2
    values = struct.unpack(f"<{frames}h", data[:frames * 2])
    peak = max(abs(v) for v in values) / 32768.0
    rms = math.sqrt(sum(v * v for v in values) / frames) / 32768.0
    low, high = HURT_WINDOW if recipe["event"] == "hurt" else DEATH_WINDOW
    if not round(low * SAMPLE_RATE) <= frames <= round(high * SAMPLE_RATE):
        return f"{frames} frames outside {low}-{high} s", frames, peak, rms
    if not 0.2 <= peak <= 0.9:
        return f"peak {peak:.3f} outside 0.2-0.9", frames, peak, rms
    if rms < 0.02:
        return f"RMS {rms:.4f} below 0.02", frames, peak, rms
    return None, frames, peak, rms


def generate_creature_vocals(out_dir):
    """Generate and check all 42 species vocals, then move them into out_dir.

    Everything is generated and checked in a staging directory first; any
    failure leaves out_dir untouched. The final os.replace loop is not atomic
    as a whole: if it is interrupted, rerunning the generator completes it.
    Returns False on failure.
    """
    recipes = vocal_recipes()
    staging = tempfile.mkdtemp(prefix=".noirpx-vocals-", dir=os.path.dirname(os.path.abspath(out_dir)))
    try:
        frames_by_file = {}
        total_bytes = 0
        print(f"{'file':<38} {'f0 Hz':>8} {'frames':>7} {'sec':>6} {'peak':>6} {'rms':>6} {'bytes':>7}")
        for recipe in recipes:
            name = vocal_file_name(recipe["species"], recipe["event"])
            wav_path = os.path.join(staging, name[:-4] + ".wav")
            caf_path = os.path.join(staging, name)
            write_wav(wav_path, vocal_samples(recipe))
            converted = convert_to_caf_int16(wav_path, caf_path)
            os.remove(wav_path)
            if not converted:
                print(f"FAIL {name}: afconvert failed", file=sys.stderr)
                return False
            error, frames, peak, rms = check_vocal_caf(caf_path, recipe)
            if error:
                print(f"FAIL {name}: {error}", file=sys.stderr)
                return False
            size = os.path.getsize(caf_path)
            total_bytes += size
            frames_by_file[name] = frames
            print(f"{name:<38} {recipe['f0']:>8.1f} {frames:>7} {frames / SAMPLE_RATE:>6.3f} "
                  f"{peak:>6.3f} {rms:>6.3f} {size:>7}")
        for species_id in VOCAL_SPECIES:
            hurt = frames_by_file[vocal_file_name(species_id, "hurt")]
            death = frames_by_file[vocal_file_name(species_id, "death")]
            if death <= hurt:
                print(f"FAIL {species_id}: death ({death} frames) not longer than hurt ({hurt})", file=sys.stderr)
                return False
        if total_bytes > VOCAL_TOTAL_BYTES_LIMIT:
            print(f"FAIL total {total_bytes} bytes exceeds {VOCAL_TOTAL_BYTES_LIMIT}", file=sys.stderr)
            return False
        print(f"\nTotal creature vocal .caf size ({len(recipes)} files): {total_bytes} bytes "
              f"({total_bytes/1024:.1f} KB, {total_bytes/(1024*1024):.2f} MB)")
        for name in vocal_file_names():
            os.replace(os.path.join(staging, name), os.path.join(out_dir, name))
    finally:
        shutil.rmtree(staging, ignore_errors=True)
    return True


def verify(out_dir, creature_vocals_only):
    """Regenerate into a temp dir and compare CAF data bytes with out_dir. Returns True if all match."""
    names = vocal_file_names()
    if not creature_vocals_only:
        names = [f"{name}.caf" for name in LEGACY_TARGETS] + names
    scratch = tempfile.mkdtemp(prefix="noirpx-audio-verify-")
    try:
        if not creature_vocals_only and not generate_legacy_assets(scratch):
            return False
        if not generate_creature_vocals(scratch):
            return False
        mismatches = 0
        for name in names:
            existing = os.path.join(out_dir, name)
            if not os.path.exists(existing):
                print(f"MISMATCH {name}: missing in {out_dir}")
                mismatches += 1
                continue
            _, fresh_data = read_caf(os.path.join(scratch, name))
            _, existing_data = read_caf(existing)
            if fresh_data != existing_data:
                first = next(
                    (i for i, (a, b) in enumerate(zip(fresh_data, existing_data)) if a != b),
                    min(len(fresh_data), len(existing_data)),
                )
                print(f"MISMATCH {name}: generated {len(fresh_data)} data bytes, "
                      f"existing {len(existing_data)}, first difference at byte {first}")
                mismatches += 1
    finally:
        shutil.rmtree(scratch, ignore_errors=True)
    print(f"verify: {len(names) - mismatches}/{len(names)} files match, {mismatches} mismatched")
    return mismatches == 0


def main():
    parser = argparse.ArgumentParser(description="Generate Noirpx synthesized .caf audio assets.")
    parser.add_argument("out_dir", nargs="?", default=DEFAULT_OUT_DIR)
    parser.add_argument("--creature-vocals", action="store_true",
                        help="generate only the 42 per-species creature vocals")
    parser.add_argument("--verify", action="store_true",
                        help="regenerate into a temp dir and compare CAF data bytes with out_dir")
    parser.add_argument("--list", action="store_true",
                        help="print the bundle file names this script owns and exit")
    args = parser.parse_args()

    if args.list:
        print("\n".join([f"{name}.caf" for name in LEGACY_TARGETS] + vocal_file_names()))
        return

    if args.verify:
        sys.exit(0 if verify(args.out_dir, args.creature_vocals) else 1)

    os.makedirs(args.out_dir, exist_ok=True)
    if not args.creature_vocals and not generate_legacy_assets(args.out_dir):
        sys.exit(1)
    if not generate_creature_vocals(args.out_dir):
        sys.exit(1)


if __name__ == "__main__":
    main()
