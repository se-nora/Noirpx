#!/usr/bin/env python3
"""A stand-in for `SimBenchmark --phased [--audio-sink]`, for
test-measure-audio-sink-cost.sh. It accepts only those two argument lists.

FAKE_STATE is a directory holding a call counter and `invocations.log` (one line
per call: `plain` or `sink`); call c belongs to pair c // 2. FAKE_MODE picks the
output: resolved, unresolved, zero-cost, two-pairs (the resolved numbers),
zero-instructions (sink idle_cave scan reads INSTRUCTIONS=0), missing-instructions
(plain cave_run_512x256 phased-2 has no INSTRUCTIONS), nondigit-instructions,
signed-instructions and nonascii-instructions (sink idle_cave scan reads
INSTRUCTIONS=12a, -5 or two Arabic-Indic digits), digest-differs (sink
fire_oil_burn phased-4 digest differs), four-only (the resolved deltas at 4
workers, the unresolved ones at 1 and 2), one-only (the reverse) or fails (the
benchmark's own error for a zero counter, exit 1).

Plain instructions are 1e9 * (scene index + 1) + 1e7 * workers + 1000 * pair, so
the plain spread over three pairs is 2000. The sink adds a delta on the dense
scenes: resolved +5000 sand (not worth optimizing), +50 million water (above 1%
of its ~2.04e9), -10000 fire (anomalous); unresolved +500 on all three (below the
spread); zero-cost 0 on all three, with no pair term (spread 0).
"""
import os
import sys

SCENES = ("sand_avalanche", "water_oil_pool", "fire_oil_burn", "idle_cave", "cave_run_512x256")
SCHEDULES = (("scan", 0), ("phased", 1), ("phased", 2), ("phased", 4))
DELTAS = {
    "resolved": {"sand_avalanche": 5_000, "water_oil_pool": 50_000_000, "fire_oil_burn": -10_000},
    "unresolved": {"sand_avalanche": 500, "water_oil_pool": 500, "fire_oil_burn": 500},
    "zero-cost": {"sand_avalanche": 0, "water_oil_pool": 0, "fire_oil_burn": 0},
}
BAD_INSTRUCTION_VALUES = {
    "nondigit-instructions": "12a",
    "signed-instructions": "-5",
    "nonascii-instructions": "\u0661\u0662",
}
MODES = ("resolved", "unresolved", "zero-cost", "two-pairs", "zero-instructions",
         "missing-instructions", "digest-differs", "four-only", "one-only", "fails",
         *BAD_INSTRUCTION_VALUES)


def instructions(scene_index, workers, pair, with_pair_term):
    return 1_000_000_000 * (scene_index + 1) + 10_000_000 * workers + (1_000 * pair if with_pair_term else 0)


def run_line(mode, sink, pair, scene_index, schedule, workers):
    scene = SCENES[scene_index]
    kind = "resolved" if mode in ("two-pairs", "zero-instructions", "missing-instructions",
                                  "digest-differs", *BAD_INSTRUCTION_VALUES) else mode
    if mode == "four-only":
        kind = "resolved" if workers == 4 else "unresolved"
    elif mode == "one-only":
        kind = "resolved" if workers == 1 else "unresolved"
    value = instructions(scene_index, workers, pair, mode != "zero-cost")
    if sink:
        value += DELTAS[kind].get(scene, 0)
    digest = f"{(scene_index + 1) * 0x1111111111111111:016x}"
    if mode == "digest-differs" and sink and scene == "fire_oil_burn" and schedule == "phased" and workers == 4:
        digest = f"{0xdeadbeefdeadbeef:016x}"
    instruction_field = f" INSTRUCTIONS={value}"
    if mode == "zero-instructions" and sink and scene == "idle_cave" and schedule == "scan":
        instruction_field = " INSTRUCTIONS=0"
    if mode in BAD_INSTRUCTION_VALUES and sink and scene == "idle_cave" and schedule == "scan":
        instruction_field = f" INSTRUCTIONS={BAD_INSTRUCTION_VALUES[mode]}"
    if mode == "missing-instructions" and not sink and scene == "cave_run_512x256" \
            and schedule == "phased" and workers == 2:
        instruction_field = ""
    return (f"SCENE={scene} MODE={schedule} WORKERS={workers} TICKS=100 P50_TICK_US=10 "
            f"P95_TICK_US={20 + workers} MAX_TICK_US=30 ACTING_CELLS=5 DIGEST={digest}"
            f"{instruction_field} COUNTS=Sand:1"
            + (" AUDIO_EVENTS=7" if sink else ""))


def summary_line(scene):
    return (f"SCENE={scene} SPEEDUP_P1_OVER_P2=1.00 SPEEDUP_P1_OVER_P4=1.00 SCAN_OVER_P1=1.00 "
            f"SCAN_OVER_P2=1.00 SCAN_OVER_P4=1.00 PHASED_DIGEST_MATCH=yes")


def main():
    arguments = sys.argv[1:]
    if arguments not in (["--phased"], ["--phased", "--audio-sink"]):
        print(f"usage: {sys.argv[0]} --phased [--audio-sink]", file=sys.stderr)
        return 2
    sink = "--audio-sink" in arguments
    mode = os.environ["FAKE_MODE"]
    if mode not in MODES:
        print(f"unknown FAKE_MODE: {mode}", file=sys.stderr)
        return 2
    state = os.environ["FAKE_STATE"]
    os.makedirs(state, exist_ok=True)
    counter_path = os.path.join(state, "count")
    call = 0
    if os.path.exists(counter_path):
        with open(counter_path) as handle:
            call = int(handle.read())
    with open(counter_path, "w") as handle:
        handle.write(str(call + 1))
    with open(os.path.join(state, "invocations.log"), "a") as handle:
        handle.write("sink\n" if sink else "plain\n")
    if mode == "fails":
        print("Error: no instructions-retired count for SCENE=sand_avalanche schedule scan: "
              "proc_pid_rusage reported 0 instructions retired", file=sys.stderr)
        return 1
    pair = call // 2
    for scene_index, scene in enumerate(SCENES):
        for schedule, workers in SCHEDULES:
            print(run_line(mode, sink, pair, scene_index, schedule, workers))
        print(summary_line(scene))
    return 0


if __name__ == "__main__":
    sys.exit(main())
