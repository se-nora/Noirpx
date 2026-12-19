#!/usr/bin/env python3
"""Measures what the audio contact sink costs on the phased schedule.

Usage (from the worktree root, after `swift build -c release --product SimBenchmark`):

  python3 scripts/measure-audio-sink-cost.py pair --out DIR
                                          [--binary .build/release/SimBenchmark]
                                          [--load-threshold 2.0] [--wait-cap-seconds 1200]
      Waits until the 1-minute load average is below the threshold (polls every
      15 s, every sample goes to DIR/load-samples.tsv), then runs
      `SimBenchmark --phased` and `SimBenchmark --phased --audio-sink` once each
      under `/usr/bin/time -l`, in alternating order (even pair index: plain
      first), checks the output and appends one row to DIR/ledger.tsv. The gate
      waits of all pairs together are capped; when the cap is reached an
      UNRESOLVED row ends the ledger and every later `pair` prints it.
  python3 scripts/measure-audio-sink-cost.py timing-summary --out DIR
      Markdown table of the ledger: per dense scene the 4-worker P95 values and
      the verdict, then the whole-invocation CPU line and the load line.
      Process CPU is per `--phased` invocation (5 scenes x 3 worker counts), so it
      is not separable per scene and is printed once. Exits 3 (after printing
      everything) when any scene verdict is unresolved, 0 only when all are
      resolved.
  python3 scripts/measure-audio-sink-cost.py allocation-table OFF ON [PARENT]
      Markdown table of `SimBenchmark --allocations` outputs: sink off, sink on
      (`--allocations --audio-sink`) and optionally the parent tree's.
  python3 scripts/measure-audio-sink-cost.py instructions-pair --out DIR
                                          [--binary .build/release/SimBenchmark]
      Runs `SimBenchmark --phased` and `SimBenchmark --phased --audio-sink` once
      each, in alternating order (even pair index: plain first), checks both
      outputs (digests equal, INSTRUCTIONS above zero on every line) and appends
      the dense-scene instructions-retired counts at 4 and 1 workers to
      DIR/instructions-ledger.tsv. Instructions retired do not depend on machine
      load, so there is no load gate, no priority check and no waiting.
  python3 scripts/measure-audio-sink-cost.py instructions-summary --out DIR
      Per worker count (4 required, 1 supplementary) a Markdown table of the
      instructions ledger: per dense scene the per-pair counts, the plain spread,
      the median per-pair sink-plain delta and a verdict (resolved when the
      delta exceeds the spread, with at least 3 pairs). The last line is
      `RESULT workers=4 ...`. Exits 3 (after printing everything) unless all
      three dense scenes are resolved at 4 workers, then 0.

`pair` and `timing-summary` stay load-gated wall-clock measurements.

Exit codes: 0 ok, 1 measurement error or bad input (`error: <reason>` on stderr),
2 usage, 3 unresolved.
"""
import argparse
import math
import os
import re
import statistics
import subprocess
import sys
import time
from datetime import datetime
from decimal import Decimal, InvalidOperation

DENSE_SCENES = ("sand_avalanche", "water_oil_pool", "fire_oil_burn")
MIN_PAIRS = 5
MIN_PRIORITY = 31
POLL_SECONDS = 15
OPTIMIZE_THRESHOLD_MS = 0.2
VARIANTS = ("plain", "sink")
TIME_LINE = re.compile(r"([\d.]+) real\s+([\d.]+) user\s+([\d.]+) sys")
INSTRUCTION_LEDGER = "instructions-ledger.tsv"
MIN_INSTRUCTION_PAIRS = 3
INSTRUCTION_WORKERS = ("4", "1")
PAIR_FIELDS = (
    ["pair", "order", "wait_s"]
    + [f"{variant}_{field}" for variant in VARIANTS
       for field in ("real", "user", "sys", "pri", "load_start", "load_end")]
    + [f"{variant}_p95_{scene}" for variant in VARIANTS for scene in DENSE_SCENES]
)
INSTRUCTION_PAIR_FIELDS = (
    ["pair", "order"]
    + [f"{variant}_instructions_{scene}_w{workers}" for variant in VARIANTS
       for workers in INSTRUCTION_WORKERS for scene in DENSE_SCENES]
)


class MeasurementError(Exception):
    """A result that must not be recorded or compared."""


# MARK: Number parsing

def whole_number(text, what):
    try:
        return int(text)
    except ValueError:
        raise MeasurementError(f"{what}: {text!r} is not an integer")


def finite_float(text, what):
    try:
        value = float(text)
    except ValueError:
        raise MeasurementError(f"{what}: {text!r} is not a number")
    if not math.isfinite(value):
        raise MeasurementError(f"{what}: {text!r} is not finite")
    return value


def finite_decimal(text, what):
    try:
        value = Decimal(text)
    except InvalidOperation:
        raise MeasurementError(f"{what}: {text!r} is not a number")
    if not value.is_finite():
        raise MeasurementError(f"{what}: {text!r} is not finite")
    return value


# MARK: Output parsing

def parse_fields(line):
    """KEY=VALUE tokens of a line, in order; tokens without `=` are ignored."""
    fields = {}
    for token in line.split():
        key, separator, value = token.partition("=")
        if separator:
            fields[key] = value
    return fields


def run_key(fields):
    return (fields["SCENE"], fields["MODE"], fields["WORKERS"])


def parse_phased_output(text, label):
    """(run lines by (scene, mode, workers), summary lines) of `--phased` output."""
    runs = {}
    summaries = []
    for line in text.splitlines():
        fields = parse_fields(line)
        if "SCENE" not in fields:
            continue
        if "PHASED_DIGEST_MATCH" in fields:
            summaries.append(fields)
        elif "MODE" in fields and "WORKERS" in fields:
            key = run_key(fields)
            if key in runs:
                raise MeasurementError(f"{label}: duplicate line for {key}")
            runs[key] = fields
    return runs, summaries


def checked_phased_runs(plain_text, sink_text):
    """(plain runs, sink runs) of a `--phased` pair after the fail-closed checks."""
    parsed = {}
    for label, text in (("plain", plain_text), ("sink", sink_text)):
        runs, summaries = parse_phased_output(text, label)
        if not summaries:
            raise MeasurementError(f"{label}: no PHASED_DIGEST_MATCH summary line")
        for summary in summaries:
            if summary["PHASED_DIGEST_MATCH"] != "yes":
                raise MeasurementError(
                    f"{label}: PHASED_DIGEST_MATCH={summary['PHASED_DIGEST_MATCH']} "
                    f"for {summary['SCENE']}")
        for key, fields in runs.items():
            has_events = "AUDIO_EVENTS" in fields
            if label == "sink" and not has_events:
                raise MeasurementError(f"sink: {key} has no AUDIO_EVENTS")
            if label == "plain" and has_events:
                raise MeasurementError(f"plain: {key} carries AUDIO_EVENTS")
        parsed[label] = runs
    plain_runs, sink_runs = parsed["plain"], parsed["sink"]
    if set(plain_runs) != set(sink_runs):
        raise MeasurementError("plain and sink runs cover different (scene, mode, workers)")
    for key, plain_fields in plain_runs.items():
        if plain_fields.get("DIGEST") != sink_runs[key].get("DIGEST"):
            raise MeasurementError(f"SINK_CHANGED_DIGEST {key}")
    return plain_runs, sink_runs


def check_phased_pair(plain_text, sink_text):
    """Dense-scene 4-worker P95 values (plain, sink) after the fail-closed checks."""
    plain_runs, sink_runs = checked_phased_runs(plain_text, sink_text)
    result = {}
    for scene in DENSE_SCENES:
        for label, runs in (("plain", plain_runs), ("sink", sink_runs)):
            key = (scene, "phased", "4")
            if key not in runs:
                raise MeasurementError(f"{label}: no MODE=phased WORKERS=4 line for {scene}")
            value = runs[key].get("P95_TICK_US")
            if value is None or not value.isdigit():
                raise MeasurementError(f"{label}: {scene} has no numeric P95_TICK_US")
            result[(label, scene)] = int(value)
    return result


def instruction_pair_values(plain_text, sink_text):
    """{(variant, scene, workers): instructions} of the dense scenes at every
    instructions worker count, after the fail-closed checks of both outputs."""
    plain_runs, sink_runs = checked_phased_runs(plain_text, sink_text)
    runs_by_label = {"plain": plain_runs, "sink": sink_runs}
    for label, runs in runs_by_label.items():
        for key, fields in runs.items():
            value = fields.get("INSTRUCTIONS")
            if value is None:
                raise MeasurementError(f"{label}: {key} has no INSTRUCTIONS")
            if not (value.isascii() and value.isdigit()):
                raise MeasurementError(
                    f"{label}: {key} INSTRUCTIONS={value!r} is not a whole number")
            if int(value) == 0:
                raise MeasurementError(
                    f"{label}: {key} INSTRUCTIONS=0; the counter must read above zero")
    result = {}
    for scene in DENSE_SCENES:
        for workers in INSTRUCTION_WORKERS:
            key = (scene, "phased", workers)
            for label, runs in runs_by_label.items():
                if key not in runs:
                    raise MeasurementError(
                        f"{label}: no MODE=phased WORKERS={workers} line for {scene}")
                result[(label, scene, workers)] = int(runs[key]["INSTRUCTIONS"])
    return result


# MARK: Ledger

def ledger_path(out):
    return os.path.join(out, "ledger.tsv")


def read_ledger(out):
    """(pair rows as dicts, UNRESOLVED row fields or None)."""
    pairs = []
    unresolved = None
    path = ledger_path(out)
    if not os.path.exists(path):
        return pairs, unresolved
    with open(path) as handle:
        for line in handle.read().splitlines():
            columns = line.split("\t")
            if columns[0] == "UNRESOLVED":
                unresolved = columns
            elif columns[0] == "PAIR":
                if len(columns) - 1 != len(PAIR_FIELDS):
                    raise MeasurementError(f"{path}: malformed PAIR row")
                pairs.append(dict(zip(PAIR_FIELDS, columns[1:])))
            elif line:
                raise MeasurementError(f"{path}: unknown row kind {columns[0]!r}")
    return pairs, unresolved


def append_row_to(path, columns):
    with open(path, "a") as handle:
        handle.write("\t".join(str(column) for column in columns) + "\n")


def append_row(out, columns):
    append_row_to(ledger_path(out), columns)


def unresolved_message(row):
    return f"UNRESOLVED load={row[2]} waited={row[3]}s"


# MARK: pair

def now_iso():
    return datetime.now().astimezone().isoformat(timespec="seconds")


def load_triple():
    return os.getloadavg()


def own_priority():
    result = subprocess.run(["ps", "-o", "pri=", "-p", str(os.getpid())],
                            capture_output=True, text=True)
    try:
        return int(result.stdout.strip())
    except ValueError:
        raise MeasurementError(f"cannot read the scheduling priority: {result.stdout!r}")


def wait_for_quiet_machine(out, threshold, cap_seconds, earlier_wait):
    """Seconds waited, or None when the cap ran out first (UNRESOLVED row appended)."""
    started = time.monotonic()
    samples_path = os.path.join(out, "load-samples.tsv")
    while True:
        l1, l5, l15 = load_triple()
        with open(samples_path, "a") as handle:
            handle.write(f"{now_iso()}\t{l1:.2f}\t{l5:.2f}\t{l15:.2f}\n")
        waited = time.monotonic() - started
        if l1 < threshold:
            return waited
        remaining = cap_seconds - earlier_wait - waited
        if remaining <= 0:
            total = int(round(earlier_wait + waited))
            append_row(out, ["UNRESOLVED", now_iso(), f"{l1:.2f}/{l5:.2f}/{l15:.2f}", total])
            return None
        time.sleep(min(POLL_SECONDS, remaining))


def timed_run(binary, flags, stdout_path, stderr_path):
    load_start = load_triple()[0]
    priority = own_priority()
    with open(stdout_path, "w") as stdout, open(stderr_path, "w") as stderr:
        completed = subprocess.run(["/usr/bin/time", "-l", binary] + flags,
                                   stdout=stdout, stderr=stderr)
    load_end = load_triple()[0]
    if completed.returncode != 0:
        raise MeasurementError(f"{' '.join(flags)} exited {completed.returncode} "
                               f"(see {stderr_path})")
    with open(stderr_path) as handle:
        match = TIME_LINE.search(handle.read())
    if match is None:
        raise MeasurementError(f"no /usr/bin/time line in {stderr_path}")
    real, user, system = match.groups()
    return {"real": real, "user": user, "sys": system, "pri": priority,
            "load_start": f"{load_start:.2f}", "load_end": f"{load_end:.2f}"}


def command_pair(args):
    binary = args.binary
    if not (os.path.isfile(binary) and os.access(binary, os.X_OK)):
        print(f"error: {binary} is not an executable file", file=sys.stderr)
        return 2
    os.makedirs(args.out, exist_ok=True)
    pairs, unresolved = read_ledger(args.out)
    if unresolved is not None:
        print(unresolved_message(unresolved))
        return 3
    earlier_wait = sum(finite_float(pair["wait_s"], "ledger wait_s") for pair in pairs)
    waited = wait_for_quiet_machine(args.out, args.load_threshold,
                                    args.wait_cap_seconds, earlier_wait)
    if waited is None:
        print(unresolved_message(read_ledger(args.out)[1]))
        return 3
    index = len(pairs)
    number = f"{index + 1:02d}"
    order = VARIANTS if index % 2 == 0 else tuple(reversed(VARIANTS))
    runs = {}
    for variant in order:
        flags = ["--phased"] + (["--audio-sink"] if variant == "sink" else [])
        runs[variant] = timed_run(
            binary, flags,
            os.path.join(args.out, f"pair-{number}-{variant}.out"),
            os.path.join(args.out, f"pair-{number}-{variant}.err"))
    outputs = {}
    for variant in VARIANTS:
        with open(os.path.join(args.out, f"pair-{number}-{variant}.out")) as handle:
            outputs[variant] = handle.read()
    p95 = check_phased_pair(outputs["plain"], outputs["sink"])
    row = ["PAIR", index + 1, "-".join(order), f"{waited:.0f}"]
    for variant in VARIANTS:
        run = runs[variant]
        row += [run[field] for field in ("real", "user", "sys", "pri", "load_start", "load_end")]
    for variant in VARIANTS:
        row += [p95[(variant, scene)] for scene in DENSE_SCENES]
    append_row(args.out, row)
    print(f"PAIR {index + 1} recorded")
    return 0


# MARK: instructions-pair

def instruction_ledger_path(out):
    return os.path.join(out, INSTRUCTION_LEDGER)


def read_instruction_ledger(out):
    """PAIR rows of the instructions ledger as dicts; [] when there is no file."""
    path = instruction_ledger_path(out)
    if not os.path.exists(path):
        return []
    pairs = []
    with open(path) as handle:
        for line in handle.read().splitlines():
            columns = line.split("\t")
            if columns[0] == "PAIR":
                if len(columns) - 1 != len(INSTRUCTION_PAIR_FIELDS):
                    raise MeasurementError(
                        f"{path}: malformed PAIR row (expected "
                        f"{len(INSTRUCTION_PAIR_FIELDS) + 1} columns, found {len(columns)})")
                pairs.append(dict(zip(INSTRUCTION_PAIR_FIELDS, columns[1:])))
            elif line:
                raise MeasurementError(f"{path}: unknown row kind {columns[0]!r}")
    return pairs


def ledger_instruction_count(pair, column):
    """One instruction column of a ledger row: ASCII digits only, above zero."""
    text = pair[column]
    where = f"ledger PAIR {pair['pair']} {column}"
    if not (text.isascii() and text.isdigit()):
        raise MeasurementError(f"{where}: {text!r} is not a whole number")
    if int(text) == 0:
        raise MeasurementError(f"{where}: 0; the counter must read above zero")
    return int(text)


def untimed_run(binary, flags, stdout_path, stderr_path):
    with open(stdout_path, "w") as stdout, open(stderr_path, "w") as stderr:
        completed = subprocess.run([binary] + flags, stdout=stdout, stderr=stderr)
    if completed.returncode != 0:
        with open(stderr_path) as handle:
            lines = [line.strip() for line in handle.read().splitlines() if line.strip()]
        detail = f": {lines[-1]}" if lines else ""
        raise MeasurementError(f"{' '.join(flags)} exited {completed.returncode} "
                               f"(see {stderr_path}){detail}")


def command_instructions_pair(args):
    binary = args.binary
    if not (os.path.isfile(binary) and os.access(binary, os.X_OK)):
        print(f"error: {binary} is not an executable file", file=sys.stderr)
        return 2
    os.makedirs(args.out, exist_ok=True)
    index = len(read_instruction_ledger(args.out))
    number = f"{index + 1:02d}"
    order = VARIANTS if index % 2 == 0 else tuple(reversed(VARIANTS))
    outputs = {}
    for variant in order:
        flags = ["--phased"] + (["--audio-sink"] if variant == "sink" else [])
        out_path = os.path.join(args.out, f"instructions-pair-{number}-{variant}.out")
        untimed_run(binary, flags, out_path,
                    os.path.join(args.out, f"instructions-pair-{number}-{variant}.err"))
        with open(out_path) as handle:
            outputs[variant] = handle.read()
    values = instruction_pair_values(outputs["plain"], outputs["sink"])
    row = ["PAIR", index + 1, "-".join(order)]
    row += [values[(variant, scene, workers)] for variant in VARIANTS
            for workers in INSTRUCTION_WORKERS for scene in DENSE_SCENES]
    append_row_to(instruction_ledger_path(args.out), row)
    print(f"PAIR {index + 1} recorded")
    return 0


# MARK: instructions-summary

def number_text(value, signed=False):
    """Whole values as integers, a median of two counts that ends in .5 with one decimal."""
    if value is None:
        return "n/a"
    if value == int(value):
        return f"{int(value):+}" if signed else f"{int(value)}"
    return f"{value:+.1f}" if signed else f"{value:.1f}"


def instruction_verdict(plain, sink):
    """Figures and verdict of one scene's per-pair instruction counts."""
    count = len(plain)
    result = {"pairs": count, "spread": None, "delta": None, "median_plain": None,
              "percent": "n/a", "verdict": "", "optimize": "no", "resolved": False}
    if count:
        result["spread"] = max(plain) - min(plain)
        result["delta"] = statistics.median([s - p for p, s in zip(plain, sink)])
        result["median_plain"] = statistics.median(plain)
        result["percent"] = f"{100 * result['delta'] / result['median_plain']:+.4f}%"
    if count < MIN_INSTRUCTION_PAIRS:
        result["verdict"] = f"unresolved (pairs {count} < {MIN_INSTRUCTION_PAIRS})"
        return result
    delta, spread = result["delta"], result["spread"]
    if abs(delta) <= spread:
        result["verdict"] = "unresolved (spread)"
        return result
    result["resolved"] = True
    result["verdict"] = ("resolved, anomalous (sink below plain)" if delta < 0
                         else "resolved")
    if delta > 0 and delta * 100 > result["median_plain"]:
        result["optimize"] = "yes"
    return result


def command_instructions_summary(args):
    pairs = read_instruction_ledger(args.out)
    if not pairs:
        print(f"error: no PAIR rows in {instruction_ledger_path(args.out)}", file=sys.stderr)
        return 1
    series = {}
    for workers in INSTRUCTION_WORKERS:
        for scene in DENSE_SCENES:
            series[(scene, workers)] = tuple(
                [ledger_instruction_count(
                    pair, f"{variant}_instructions_{scene}_w{workers}")
                 for pair in pairs] for variant in VARIANTS)
    required = INSTRUCTION_WORKERS[0]
    required_result = None
    for workers in INSTRUCTION_WORKERS:
        role = "required" if workers == required else "supplementary"
        noun = "worker" if workers == "1" else "workers"
        print(f"## {workers} {noun} ({role})")
        print()
        print("| Scene | pairs | plain instructions | sink instructions | plain spread "
              "| median delta sink-plain | median plain | delta % of median plain "
              "| verdict | optimize |")
        print("|---|---|---|---|---|---|---|---|---|---|")
        resolved, optimize, anomalous = [], [], []
        for scene in DENSE_SCENES:
            plain, sink = series[(scene, workers)]
            figures = instruction_verdict(plain, sink)
            if figures["resolved"]:
                resolved.append(scene)
                if figures["delta"] < 0:
                    anomalous.append(scene)
            if figures["optimize"] == "yes":
                optimize.append(scene)
            print(f"| {scene} | {figures['pairs']} | {', '.join(map(str, plain))} "
                  f"| {', '.join(map(str, sink))} | {number_text(figures['spread'])} "
                  f"| {number_text(figures['delta'], signed=True)} "
                  f"| {number_text(figures['median_plain'])} | {figures['percent']} "
                  f"| {figures['verdict']} | {figures['optimize']} |")
        print()
        if workers == required:
            required_result = (len(resolved), optimize, anomalous)
    count, optimize, anomalous = required_result
    print(f"RESULT workers={required} resolved={count}/{len(DENSE_SCENES)} "
          f"optimize={','.join(optimize) or 'none'} anomalous={','.join(anomalous) or 'none'}")
    return 0 if count == len(DENSE_SCENES) else 3


# MARK: timing-summary

def stats_text(values):
    if not values:
        return "n/a"
    return f"{min(values):.2f}/{statistics.median(values):.2f}/{max(values):.2f}"


def scene_verdict(pairs, unresolved, plain, sink, priorities):
    """First applicable verdict; spread test is on the 4-worker P95 values in ms."""
    if unresolved is not None:
        return "unresolved (load gate)"
    if len(pairs) < MIN_PAIRS:
        return f"unresolved (pairs {len(pairs)} < {MIN_PAIRS})"
    if min(priorities) < MIN_PRIORITY:
        return f"unresolved (PRI {min(priorities)} < {MIN_PRIORITY})"
    spread = (max(plain) - min(plain)) / 1000
    diff = statistics.median([(s - p) / 1000 for p, s in zip(plain, sink)])
    if abs(diff) <= spread:
        return "unresolved (spread)"
    if diff <= OPTIMIZE_THRESHOLD_MS:
        return f"resolved <= {OPTIMIZE_THRESHOLD_MS} ms"
    return f"resolved > {OPTIMIZE_THRESHOLD_MS} ms: optimize"


def command_timing_summary(args):
    pairs, unresolved = read_ledger(args.out)
    if not pairs and unresolved is None:
        print(f"error: no ledger rows in {ledger_path(args.out)}", file=sys.stderr)
        return 1
    priorities = [whole_number(pair[f"{variant}_pri"], f"ledger {variant}_pri")
                  for pair in pairs for variant in VARIANTS]
    series = {}
    for scene in DENSE_SCENES:
        series[scene] = tuple(
            [whole_number(pair[f"{variant}_p95_{scene}"], f"ledger {variant}_p95_{scene}")
             for pair in pairs] for variant in VARIANTS)
    cpu = {variant: [finite_float(pair[f"{variant}_user"], f"ledger {variant}_user")
                     + finite_float(pair[f"{variant}_sys"], f"ledger {variant}_sys")
                     for pair in pairs] for variant in VARIANTS}
    starts = [finite_float(pair[f"{variant}_load_start"], f"ledger {variant}_load_start")
              for pair in pairs for variant in VARIANTS]
    samples = []
    samples_path = os.path.join(args.out, "load-samples.tsv")
    if os.path.exists(samples_path):
        with open(samples_path) as handle:
            for line in handle.read().splitlines():
                if not line:
                    continue
                columns = line.split("\t")
                if len(columns) < 2:
                    raise MeasurementError(f"{samples_path}: malformed row {line!r}")
                samples.append(finite_float(columns[1], f"{samples_path} load"))
    total_wait = sum(finite_float(pair["wait_s"], "ledger wait_s") for pair in pairs)
    if unresolved is not None:
        if len(unresolved) < 4:
            raise MeasurementError(f"{ledger_path(args.out)}: malformed UNRESOLVED row")
        total_wait = max(total_wait, finite_float(unresolved[3], "ledger UNRESOLVED wait"))
    print("| Scene | pairs | plain P95 (us) | sink P95 (us) | plain P95 spread (ms) "
          "| median P95 diff sink-plain (ms) | verdict |")
    print("|---|---|---|---|---|---|---|")
    verdicts = []
    for scene in DENSE_SCENES:
        plain, sink = series[scene]
        if pairs:
            spread = f"{(max(plain) - min(plain)) / 1000:.3f}"
            diff = f"{statistics.median([(s - p) / 1000 for p, s in zip(plain, sink)]):+.3f}"
        else:
            spread = diff = "n/a"
        verdict = scene_verdict(pairs, unresolved, plain, sink, priorities or [MIN_PRIORITY])
        verdicts.append(verdict)
        print(f"| {scene} | {len(pairs)} | {', '.join(map(str, plain)) or 'n/a'} "
              f"| {', '.join(map(str, sink)) or 'n/a'} | {spread} | {diff} | {verdict} |")
    print()
    if pairs:
        cpu_spread = max(cpu["plain"]) - min(cpu["plain"])
        cpu_diff = statistics.median([s - p for p, s in zip(cpu["plain"], cpu["sink"])])
        resolvable = "resolvable" if abs(cpu_diff) > cpu_spread else "not resolvable"
        print(f"whole-invocation CPU (user+sys of one `--phased` run, all scenes and "
              f"schedules; not separable per scene): plain spread {cpu_spread:.3f} s, "
              f"median per-pair diff sink-plain {cpu_diff:+.3f} s, {resolvable}")
    else:
        print("whole-invocation CPU: n/a (no recorded pair)")
    print(f"load 1-min min/median/max: run starts {stats_text(starts)}, "
          f"gate samples {stats_text(samples)}; total gate wait {total_wait:.0f} s; "
          f"PRI values {', '.join(map(str, sorted(set(priorities)))) or 'n/a'}")
    if unresolved is not None:
        print(unresolved_message(unresolved))
    return 3 if any(verdict.startswith("unresolved") for verdict in verdicts) else 0


# MARK: allocation-table

def parse_allocation_file(path):
    rows = {}
    order = []
    with open(path) as handle:
        for line in handle.read().splitlines():
            fields = parse_fields(line)
            if not {"SCENE", "MODE", "WORKERS"} <= set(fields):
                continue
            if "ALLOCS_PER_TICK_MEAN" not in fields and "UNAVAILABLE" not in fields:
                continue
            key = run_key(fields)
            if key in rows:
                raise MeasurementError(f"{path}: duplicate line for {key}")
            rows[key] = fields
            order.append(key)
    if not rows:
        raise MeasurementError(f"{path}: no allocation lines")
    return rows, order


def key_text(key):
    return f"{key[0]} {key[1]} {key[2]}"


def check_allocation_pair(off, on):
    errors = []
    if set(off) != set(on):
        only_off = sorted(key_text(key) for key in set(off) - set(on))
        only_on = sorted(key_text(key) for key in set(on) - set(off))
        errors.append(f"key sets differ: only in OFF {only_off}, only in ON {only_on}")
    for key in off:
        if key not in on:
            continue
        off_row, on_row = off[key], on[key]
        if "AUDIO_EVENTS" in off_row:
            errors.append(f"OFF carries AUDIO_EVENTS: {key_text(key)}")
        off_measured = "ALLOCS_PER_TICK_MEAN" in off_row
        on_measured = "ALLOCS_PER_TICK_MEAN" in on_row
        if off_measured != on_measured:
            errors.append(f"availability differs OFF vs ON: {key_text(key)}")
        elif not off_measured:
            if off_row.get("AT_TICK") != on_row.get("AT_TICK"):
                errors.append(f"AT_TICK differs OFF vs ON: {key_text(key)} "
                              f"{off_row.get('AT_TICK')} vs {on_row.get('AT_TICK')}")
        else:
            if off_row.get("DIGEST") != on_row.get("DIGEST"):
                errors.append(f"SINK_CHANGED_DIGEST {key_text(key)}")
            if "AUDIO_EVENTS" not in on_row:
                errors.append(f"ON has no AUDIO_EVENTS: {key_text(key)}")
    return errors


def measurement(fields):
    """Fields that must be equal for two rows to count as the same measurement."""
    return {name: value for name, value in fields.items() if name != "AUDIO_EVENTS"}


def check_allocation_fields(off, on):
    """Every measured row of both files carries finite numeric mean and max values;
    unavailable rows carry AT_TICK. Checked before any table line is printed."""
    for side, rows in (("OFF", off), ("ON", on)):
        for key, row in rows.items():
            if "ALLOCS_PER_TICK_MEAN" in row:
                for name in ("ALLOCS_PER_TICK_MEAN", "ALLOCS_PER_TICK_MAX"):
                    if name not in row:
                        raise MeasurementError(f"{side} {key_text(key)}: missing {name}")
                    finite_decimal(row[name], f"{side} {key_text(key)} {name}")
            elif "AT_TICK" not in row:
                raise MeasurementError(f"{side} {key_text(key)}: missing AT_TICK")


def command_allocation_table(args):
    off, order = parse_allocation_file(args.off)
    on, _ = parse_allocation_file(args.on)
    parent = parse_allocation_file(args.parent)[0] if args.parent else None
    errors = check_allocation_pair(off, on)
    if errors:
        raise MeasurementError("\n".join(errors))
    check_allocation_fields(off, on)
    header = ["Scene", "MODE", "WORKERS", "off mean", "off max", "on mean", "on max",
              "delta mean", "AUDIO_EVENTS"]
    if parent is not None:
        header += ["parent mean", "parent max", "parent == off"]
    print("| " + " | ".join(header) + " |")
    print("|" + "---|" * len(header))
    findings = []
    differing = 0
    for key in order:
        off_row, on_row = off[key], on[key]
        cells = list(key)
        if "ALLOCS_PER_TICK_MEAN" in off_row:
            delta = (finite_decimal(on_row["ALLOCS_PER_TICK_MEAN"], "ON mean")
                     - finite_decimal(off_row["ALLOCS_PER_TICK_MEAN"], "OFF mean"))
            cells += [off_row["ALLOCS_PER_TICK_MEAN"], off_row["ALLOCS_PER_TICK_MAX"],
                      on_row["ALLOCS_PER_TICK_MEAN"], on_row["ALLOCS_PER_TICK_MAX"],
                      f"{delta:+}", on_row["AUDIO_EVENTS"]]
            if key[1] == "phased" and key[2] == "1" and delta != 0:
                findings.append(f"FINDING phased-1 {key[0]} delta={delta:+}")
            if key[1] == "phased" and key[2] == "4" and abs(delta) > 2:
                findings.append(f"RECHECK phased-4 {key[0]} delta={delta:+}")
        else:
            at_tick = f"UNAVAILABLE AT_TICK={off_row['AT_TICK']}"
            cells += [at_tick, "-", at_tick, "-", "-", "-"]
        if parent is not None:
            parent_row = parent.get(key)
            if parent_row is None:
                cells += ["-", "-", "absent"]
                differing += 1
            else:
                cells += [parent_row.get("ALLOCS_PER_TICK_MEAN", "UNAVAILABLE"),
                          parent_row.get("ALLOCS_PER_TICK_MAX", "-")]
                same = measurement(parent_row) == measurement(off_row)
                cells.append("yes" if same else "no")
                differing += 0 if same else 1
        print("| " + " | ".join(cells) + " |")
    print()
    for finding in findings:
        print(finding)
    if parent is not None:
        print(f"PARENT_DIFFERS {differing} rows")
    return 0


# MARK: main

def build_parser():
    parser = argparse.ArgumentParser(prog="measure-audio-sink-cost.py",
                                     description="Audio contact sink cost on the phased schedule.")
    commands = parser.add_subparsers(dest="command", required=True)
    pair = commands.add_parser("pair", help="run one interleaved plain/sink pair")
    pair.add_argument("--out", required=True)
    pair.add_argument("--binary", default=".build/release/SimBenchmark")
    pair.add_argument("--load-threshold", type=float, default=2.0)
    pair.add_argument("--wait-cap-seconds", type=float, default=1200)
    summary = commands.add_parser("timing-summary", help="Markdown table of the recorded pairs")
    summary.add_argument("--out", required=True)
    instructions_pair = commands.add_parser(
        "instructions-pair", help="run one plain/sink pair and record instructions retired")
    instructions_pair.add_argument("--out", required=True)
    instructions_pair.add_argument("--binary", default=".build/release/SimBenchmark")
    instructions_summary = commands.add_parser(
        "instructions-summary", help="Markdown tables of the instructions ledger")
    instructions_summary.add_argument("--out", required=True)
    table = commands.add_parser("allocation-table", help="Markdown table of --allocations outputs")
    table.add_argument("off")
    table.add_argument("on")
    table.add_argument("parent", nargs="?")
    return parser


def main(argv):
    args = build_parser().parse_args(argv)
    handlers = {"pair": command_pair, "timing-summary": command_timing_summary,
                "allocation-table": command_allocation_table,
                "instructions-pair": command_instructions_pair,
                "instructions-summary": command_instructions_summary}
    try:
        return handlers[args.command](args)
    except KeyError as error:
        print(f"error: missing field {error}", file=sys.stderr)
        return 1
    except (MeasurementError, OSError, ValueError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
