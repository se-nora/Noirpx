#!/usr/bin/env python3
"""Measure the played level of every one-shot sound effect.

A take's level is the RMS of the louder half of its blocks of about 50 ms (as
to_level in scripts/audio-gen/generate_sfx.py) in dBFS, after its region is cut,
averaged to mono and scaled by its key's gain. Keys are compared within peer
groups. --propose prints the gains that balance the groups of the --before
manifest and writes no repository file.

Exit status: 0 measured (a check may still print FAIL), 1 --propose found no
table meeting every limit, 2 bad input or usage.
"""
import argparse
import array
import json
import math
import statistics
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

RESOURCE_DIR = Path(__file__).resolve().parent.parent / "AppleHost" / "Resources" / "Audio"

# name, exact keys, key prefixes
GROUPS = (
    ("wand", ("spellCast", "spellHit"), ("spellCast-",)),
    ("creature-hurt", ("creatureHurt",), ("creatureHurt-",)),
    ("creature-death", ("creatureDeath",), ("creatureDeath-",)),
    ("player", ("playerHurt", "playerDeath"), ()),
    ("pickup", ("goldPickup", "flaskCollect", "flaskPour", "flaskThrow"), ()),
    ("material", ("materialContact",), ("impact-",)),
    ("explosion-low", ("explosionLow",), ()),
    ("explosion-medium", ("explosionMedium",), ()),
    ("explosion-high", ("explosionHigh",), ()),
)
GROUP_NAMES = tuple(name for name, _, _ in GROUPS)
EXPLOSIONS = ("explosion-low", "explosion-medium", "explosion-high")

MAX_SPREAD = 2.0
MAX_PEAK = 0.99
MIN_EXCEPTION_PEAK = 0.97
MAX_MEDIAN_MOVE = 3.0
ORDERED_GAP = 2.0
# Below MAX_PEAK because afconvert and AVFoundation may decode slightly apart.
PEAK_CEILING = 0.9895
GAIN_LIMIT = 4.0  # the bundle script's
WINDOW = 1.9  # widest spread the proposed levels span
ORDER_STEP = 0.05


class BadInput(Exception):
    pass


class NoTable(Exception):
    pass


class Parser(argparse.ArgumentParser):
    def error(self, message):
        raise BadInput(f"usage: {message}")


def decibels(amplitude):
    return 20 * math.log10(amplitude)


def mono_samples(data, resource):
    """The channel average of a float32 44.1 kHz WAVE file."""
    if data[:4] != b"RIFF" or data[8:12] != b"WAVE":
        raise BadInput(f"{resource}: decoder did not write a WAVE file")
    chunks = {}
    position = 12
    while position + 8 <= len(data):
        name, size = struct.unpack_from("<4sI", data, position)
        chunks[name] = data[position + 8:position + 8 + size]
        position += 8 + size + (size & 1)
    if len(chunks.get(b"fmt ", b"")) < 16 or b"data" not in chunks:
        raise BadInput(f"{resource}: decoded file lacks a format or data chunk")
    form = chunks[b"fmt "]
    tag, channels, rate = struct.unpack_from("<HHI", form)
    bits = struct.unpack_from("<H", form, 14)[0]
    if tag == 0xFFFE and len(form) >= 26:
        tag = struct.unpack_from("<H", form, 24)[0]
    if tag != 3 or bits != 32 or channels < 1:
        raise BadInput(f"{resource}: decoded file is not float32")
    if rate != 44100:
        raise BadInput(f"{resource}: sample rate {rate}, not 44100")
    values = array.array("f", chunks[b"data"])
    if channels == 1:
        return values.tolist()
    return [sum(frame) / channels for frame in zip(*(values[c::channels] for c in range(channels)))]


def decode(resource, temp_dir):
    source = RESOURCE_DIR / resource
    if not source.is_file():
        raise BadInput(f"{resource}: file is missing")
    target = temp_dir / "decoded.wav"
    target.unlink(missing_ok=True)
    result = subprocess.run(["/usr/bin/afconvert", "-f", "WAVE", "-d", "LEF32", str(source), str(target)],
                            capture_output=True)
    if result.returncode != 0 or not target.is_file():
        raise BadInput(f"{resource}: afconvert cannot decode it")
    return mono_samples(target.read_bytes(), resource)


def louder_half_rms(mono):
    block = max(1, int(len(mono) / max(1, len(mono) // 2205)))
    count = len(mono) // block
    if count >= 2:
        energies = sorted(sum(x * x for x in mono[i * block:(i + 1) * block]) / block for i in range(count))
        loud = energies[count // 2:]
        return math.sqrt(sum(loud) / len(loud))
    return math.sqrt(sum(x * x for x in mono) / len(mono))


def measure_takes(takes):
    """(level in dB at gain 1, mono peak) of every (resource, start, frames)."""
    figures = {}
    by_resource = {}
    for take in takes:
        by_resource.setdefault(take[0], []).append(take)
    with tempfile.TemporaryDirectory() as temp:
        for resource, regions in by_resource.items():
            mono = decode(resource, Path(temp))
            for take in regions:
                _, start, frames = take
                region = mono if start < 0 else mono[start:start + frames]
                if not region or (start >= 0 and len(region) != frames):
                    raise BadInput(f"{resource}: region lies outside the file")
                rms = louder_half_rms(region)
                if rms <= 0:
                    raise BadInput(f"{resource}: take is silent")
                figures[take] = (decibels(rms), max(map(abs, region)))
    return figures


class Sound:
    def __init__(self, key, value):
        matches = [name for name, exact, prefixes in GROUPS if key in exact or key.startswith(prefixes)]
        if len(matches) != 1:
            raise BadInput(f"{key}: belongs to {len(matches)} groups")
        self.key = key
        self.group = matches[0]
        self.gain = value.get("gain")
        if type(self.gain) not in (int, float) or not self.gain > 0:
            raise BadInput(f"{key}: gain is not a positive number")
        self.takes = []
        for take in value.get("takes") or []:
            resource, start, frames = take.get("resource"), take.get("startFrame"), take.get("frames")
            whole = start is None and frames is None
            region = type(start) is int and type(frames) is int and start >= 0 and frames > 0
            if not isinstance(resource, str) or not (whole or region):
                raise BadInput(f"{key}: bad take")
            self.takes.append((resource, -1, -1) if whole else (resource, start, frames))
        if not self.takes:
            raise BadInput(f"{key}: no takes")
        self.take_set = tuple(sorted(self.takes))


def load_sounds(path):
    try:
        values = json.loads(path.read_text(encoding="utf-8"))["sounds"]
        sounds = {key: Sound(key, value) for key, value in values.items()}
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        raise BadInput(f"cannot read the sounds of manifest {path.name}") from None
    if not sounds:
        raise BadInput(f"manifest {path.name} has no sounds")
    for name in GROUP_NAMES:
        if not any(sound.group == name for sound in sounds.values()):
            raise BadInput(f"group {name} has no keys")
    owners = {}
    for sound in sounds.values():
        other = owners.setdefault(sound.take_set, sound)
        if other.group != sound.group:
            raise BadInput(f"{sound.key}: shares its takes with {other.key} of another group")
    return sounds


class Measurement:
    """Levels of one manifest's keys, grouped over its unique take sets."""

    def __init__(self, sounds, figures):
        self.sounds = sounds
        self.figures = figures
        self.sets = {name: [] for name in GROUP_NAMES}
        self.gains = {}
        self.raw = {}
        self.peak = {}
        for sound in sounds.values():
            if sound.take_set in self.gains:
                continue
            self.gains[sound.take_set] = sound.gain
            self.sets[sound.group].append(sound.take_set)
            self.raw[sound.take_set] = statistics.fmean(figures[take][0] for take in sound.takes)
            self.peak[sound.take_set] = max(figures[take][1] for take in sound.takes)

    def with_gains(self, gains):
        sounds = {}
        for key, sound in self.sounds.items():
            sounds[key] = copy = Sound.__new__(Sound)
            copy.__dict__.update(sound.__dict__, gain=gains[sound.take_set])
        return Measurement(sounds, self.figures)

    def level(self, take_set, gain=None):
        return self.raw[take_set] + decibels(self.gains[take_set] if gain is None else gain)

    def median(self, group):
        return statistics.median(self.level(s) for s in self.sets[group])

    def spread(self, group, excluded=()):
        levels = [self.level(s) for s in self.sets[group] if s not in excluded]
        return max(levels) - min(levels) if levels else 0.0

    def limiting_take(self, sound):
        return max(sound.takes, key=lambda take: self.figures[take][1])

    def peak_times_gain(self, sound):
        return self.figures[self.limiting_take(sound)][1] * sound.gain

    def keys_of(self, group):
        return [sound for sound in self.sounds.values() if sound.group == group]


class Plan:
    """What the baseline manifest fixes: medians, ceilings, floors, exceptions."""

    def __init__(self, baseline):
        self.baseline = baseline
        hit = baseline.sounds.get("spellHit")
        if hit is None:
            raise BadInput("spellHit: missing from the baseline manifest")
        self.cap = {s: min(GAIN_LIMIT, math.floor(100 * PEAK_CEILING / peak) / 100)
                    for s, peak in baseline.peak.items()}
        for sound in baseline.sounds.values():
            if self.cap[sound.take_set] <= 0:
                raise BadInput(f"{sound.key}: peak leaves no gain")
        self.ceiling = {s: baseline.level(s, cap) for s, cap in self.cap.items()}
        self.median = {name: baseline.median(name) for name in GROUP_NAMES}
        self.floor = {name: median - 2.8 for name, median in self.median.items()}
        self.hit_ceiling = self.ceiling[hit.take_set]
        self.floor["wand"] = min(self.floor["wand"], self.hit_ceiling + WINDOW)
        self.exceptions = {s for name in GROUP_NAMES for s in baseline.sets[name]
                           if self.ceiling[s] < self.floor[name] - WINDOW}
        self.wand_exempt = self.hit_ceiling + WINDOW < self.median["wand"] - MAX_MEDIAN_MOVE

    def movable(self, group):
        return [s for s in self.baseline.sets[group] if s not in self.exceptions]

    def gains_for(self, group, target, upper):
        baseline = self.baseline
        gains = {s: self.cap[s] for s in baseline.sets[group] if s in self.exceptions}
        for s in self.movable(group):
            current = baseline.gains[s]
            lowest = max(target - 0.5, self.floor[group] - 0.1)
            if current <= self.cap[s] and lowest <= baseline.level(s) <= min(target + 0.5, upper):
                gains[s] = current
            else:
                gains[s] = min(self.cap[s], math.floor(100 * 10 ** ((target - baseline.raw[s]) / 20)) / 100)
            if not gains[s] > 0:
                raise NoTable(f"{group}: target {target:.2f} dB needs a gain below 0.01")
        return gains

    def propose(self):
        """(gain per take set, final target per group)."""
        gains, targets, medians, visited = {}, {}, {}, []
        for group in sorted(GROUP_NAMES, key=lambda name: -self.median[name]):
            upper = min((self.ceiling[s] for s in self.movable(group)), default=math.inf) + WINDOW
            target = min(self.median[group], upper)
            higher = [other for other in visited if self.must_stay_above(other, group)]
            while True:
                chosen = self.gains_for(group, target, upper)
                medians[group] = statistics.median(self.baseline.level(s, g) for s, g in chosen.items())
                blocking = [other for other in higher if not medians[group] < medians[other]]
                if not blocking:
                    break
                target -= ORDER_STEP
                if target < self.floor[group] - 1e-9 or not self.movable(group):
                    raise NoTable(f"{group} cannot stay below {blocking[0]}: median {medians[group]:.2f} dB, "
                                  f"{medians[blocking[0]]:.2f} dB, floor {self.floor[group]:.2f} dB")
            gains.update(chosen)
            targets[group] = target
            visited.append(group)
        return gains, targets

    def must_stay_above(self, higher, lower):
        if self.median[higher] - self.median[lower] > ORDERED_GAP:
            return True
        return (lower in EXPLOSIONS and higher in EXPLOSIONS
                and EXPLOSIONS.index(higher) == EXPLOSIONS.index(lower) + 1
                and self.median[lower] < self.median[higher])


def verdict(passed, text):
    return f"{'PASS' if passed else 'FAIL'} {text}"


def checks(measured, plan):
    """One line per limit; `plan` is None without a baseline."""
    lines = []
    loudest = max(measured.sounds.values(), key=measured.peak_times_gain)
    highest = measured.peak_times_gain(loudest)
    lines.append(verdict(highest <= MAX_PEAK, f"peak: highest gain x peak {highest:.4f} <= {MAX_PEAK} "
                                              f"({loudest.key} {measured.limiting_take(loudest)[0]})"))
    excluded = plan.exceptions if plan else ()
    for group in GROUP_NAMES:
        spread = measured.spread(group, excluded)
        lines.append(verdict(spread <= MAX_SPREAD, f"spread {group}: {spread:.2f} dB <= {MAX_SPREAD} dB"))
    unequal = [sound.key for sound in measured.sounds.values() if sound.gain != measured.gains[sound.take_set]]
    lines.append(verdict(not unequal, "aliases: equal take sets have equal gains"
                         + (f"; unequal: {' '.join(unequal)}" if unequal else "")))

    low, medium, high = (measured.median(name) for name in EXPLOSIONS)
    figures = f"low {low:.2f}, medium {medium:.2f}, high {high:.2f} dB"
    before = [plan.median[name] for name in EXPLOSIONS] if plan else None
    if before and not before[0] < before[1] < before[2]:
        kept = medium - low >= before[1] - before[0] and high - medium >= before[2] - before[1]
        lines.append(verdict(kept, f"explosion order: before order not low < medium < high; {figures}"))
    else:
        lines.append(verdict(low < medium < high, f"explosion order: low < medium < high; {figures}"))
    if not plan:
        return lines

    for sound in measured.sounds.values():
        if sound.take_set in plan.exceptions:
            product = measured.peak_times_gain(sound)
            lines.append(verdict(MIN_EXCEPTION_PEAK <= product <= MAX_PEAK,
                                 f"exception {sound.key}: {measured.limiting_take(sound)[0]} gain x peak "
                                 f"{product:.4f} in {MIN_EXCEPTION_PEAK}...{MAX_PEAK}"))
    for group in GROUP_NAMES:
        move = measured.median(group) - plan.median[group]
        if group == "wand" and plan.wand_exempt:
            bound = plan.median[group] - (plan.hit_ceiling + WINDOW) + 0.2
            lines.append(verdict(abs(move) <= bound, f"median move {group}: exempt: spellHit ceiling "
                                                     f"C {plan.hit_ceiling:.2f}, T0 {plan.median[group]:.2f}, "
                                                     f"move {move:+.2f} dB, bound {bound:.2f} dB"))
        else:
            lines.append(verdict(abs(move) <= MAX_MEDIAN_MOVE,
                                 f"median move {group}: {move:+.2f} dB, limit {MAX_MEDIAN_MOVE} dB"))
    for higher in GROUP_NAMES:
        for lower in GROUP_NAMES:
            gap = plan.median[higher] - plan.median[lower]
            if gap > ORDERED_GAP:
                above, below = measured.median(higher), measured.median(lower)
                lines.append(verdict(above > below, f"group order {higher} > {lower}: {above:.2f} > {below:.2f} dB "
                                                    f"(before gap {gap:.2f} dB)"))
    return lines


def table(measured, plan):
    lines = [f"{'group':<17}{'key':<30}{'takes':>5}{'gain':>6}{'level':>8}{'take-min':>9}{'take-max':>9}"
             f"{'peak*gain':>10}  limiting-take"]
    for group in GROUP_NAMES:
        for sound in measured.keys_of(group):
            levels = [measured.figures[take][0] + decibels(sound.gain) for take in sound.takes]
            lines.append(f"{group:<17}{sound.key:<30}{len(sound.takes):>5}{sound.gain:>6.2f}"
                         f"{statistics.fmean(levels):>8.2f}{min(levels):>9.2f}{max(levels):>9.2f}"
                         f"{measured.peak_times_gain(sound):>10.4f}  {measured.limiting_take(sound)[0]}")
    lines.append("")
    lines.append(f"{'group':<17}{'sets':>5}{'median':>8}{'spread':>8}{'spread-without-exceptions':>27}")
    for group in GROUP_NAMES:
        without = f"{measured.spread(group, plan.exceptions):.2f}" if plan else "-"
        lines.append(f"{group:<17}{len(measured.sets[group]):>5}{measured.median(group):>8.2f}"
                     f"{measured.spread(group):>8.2f}{without:>27}")
    lines.append("")
    return lines + checks(measured, plan)


def proposal(measured, plan):
    gains, targets = plan.propose()
    proposed = plan.baseline.with_gains(gains)
    for sound in proposed.sounds.values():
        product = proposed.peak_times_gain(sound)
        if (sound.take_set in plan.exceptions and plan.cap[sound.take_set] == GAIN_LIMIT
                and product < MIN_EXCEPTION_PEAK):
            raise NoTable(f"gain limit 4.00 reached: {sound.key} {product:.4f}")
    failed = [line for line in checks(proposed, plan) if line.startswith("FAIL")]
    if failed:
        raise NoTable("\n".join(f"{key} {gains[s.take_set]:.2f}" for key, s in measured.sounds.items())
                      + "\n" + "\n".join(failed))
    lines = [f"{key} {gains[sound.take_set]:.2f}" for key, sound in measured.sounds.items()]
    lines.append("")
    lines.append(f"{'group':<17}{'T0':>8}{'F':>8}{'T':>8}  exceptions")
    for group in GROUP_NAMES:
        exceptions = [s.key for s in proposed.keys_of(group) if s.take_set in plan.exceptions]
        lines.append(f"{group:<17}{plan.median[group]:>8.2f}{plan.floor[group]:>8.2f}{targets[group]:>8.2f}"
                     f"  {' '.join(exceptions) or '-'}")
    differing = sum(sound.gain != gains[sound.take_set] for sound in measured.sounds.values())
    lines.append(f"{differing} keys differ from the measured manifest")
    return lines


def run(argv):
    parser = Parser(description=__doc__.split("\n", 1)[0])
    parser.add_argument("--manifest", type=Path, default=RESOURCE_DIR / "AudioManifest.json",
                        help="manifest to measure; resources resolve from AppleHost/Resources/Audio")
    parser.add_argument("--before", type=Path, help="baseline manifest to compare against")
    parser.add_argument("--propose", action="store_true", help="print balanced gains for the baseline")
    args = parser.parse_args(argv)
    if args.propose and args.before is None:
        parser.error("--propose requires --before")

    sounds = load_sounds(args.manifest)
    baseline = load_sounds(args.before) if args.before else None
    if baseline is not None:
        unmatched = sorted(sounds.keys() ^ baseline.keys())
        if unmatched:
            raise BadInput(f"{unmatched[0]}: in only one of the two manifests")
        for key, sound in sounds.items():
            if sound.take_set != baseline[key].take_set:
                raise BadInput(f"{key}: takes differ between the two manifests")
    figures = measure_takes(dict.fromkeys(take for sound in sounds.values() for take in sound.takes))
    measured = Measurement(sounds, figures)
    plan = Plan(Measurement(baseline, figures)) if baseline is not None else None
    if not args.propose:
        return table(measured, plan)
    for checked in (measured, plan.baseline):
        for sound in checked.sounds.values():
            if sound.gain != checked.gains[sound.take_set]:
                raise BadInput(f"{sound.key}: gain differs from another key with the same takes")
    return proposal(measured, plan)


def main():
    try:
        print("\n".join(run(sys.argv[1:])))
    except BadInput as error:
        print(f"error: {error}", file=sys.stderr)
        return 2
    except NoTable as error:
        print(f"no table meets every limit:\n{error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
