#!/usr/bin/env python3
"""Measure the app's physical footprint over a headless run that keeps painting.

  footprint-run.py STATE --out DIR [--app BINARY] [--seconds S] [--interval S]
                   [--goto-timeout S] [--request-timeout S] [--ceiling-bytes N]

STATE is cave-run or streamed-run. The script reaches it with `noirpx-headless
goto`, paints water (else sand) left and right of the character, and appends
the footprint the app reports to DIR/footprint.jsonl. DIR/footprint-summary.json
holds the start, end and maximum values; it is also printed as one line. Going
over the 2 GB limit is reported there and does not fail the run. The run fails
if the app leaves the run, stops ticking, changes seed, does not reach the state
within --goto-timeout or answer within --request-timeout, or a sample is above
--ceiling-bytes. See README, "Headless mode".
"""
import argparse
import json
import os
import signal
import socket
import subprocess
import sys
import time

SCRIPTS = os.path.dirname(os.path.realpath(__file__))
HEADLESS = os.path.join(SCRIPTS, "noirpx-headless")
DEFAULT_BINARY = os.path.join(os.path.dirname(SCRIPTS),
                              "DerivedData/mac-release/Build/Products/Release/Noirpx.app/Contents/MacOS/Noirpx")
STATES = ("cave-run", "streamed-run")
LIMIT_BYTES = 2_000_000_000
CEILING_BYTES = 16_000_000_000
# Covers app start (up to 60 s) plus one route wait of
# HeadlessCommand.defaultUntilTimeoutMilliseconds (600 s) plus the rest of the
# route, so a hung route fails with its own message first.
GOTO_TIMEOUT_SECONDS = 900
REQUEST_TIMEOUT_SECONDS = 60
STOP_TIMEOUT_SECONDS = 60
CYCLE_SECONDS = 10
MAX_INTERVAL_SECONDS = 30
END_MARGIN_SECONDS = 0.5
# Water first, then sand, by `selectMaterial` tag.
MATERIAL_TAGS = ("selectMaterial:3", "selectMaterial:2")
# Strokes as fractions of the capture: (from x, to x) at this height.
STROKE_Y = 0.2
STROKES = ((0.10, 0.30), (0.70, 0.90))


class RunFailure(Exception):
    pass


class UsageParser(argparse.ArgumentParser):
    def error(self, message):
        self.print_usage(sys.stderr)
        self.exit(64, f"{self.prog}: {message}\n")


def request(session, command):
    """Sends one command line and returns the parsed reply; fails unless ok."""
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
            client.settimeout(session["timeout"])
            client.connect(session["socket"])
            client.sendall((command + "\n").encode())
            line = b""
            while not line.endswith(b"\n"):
                chunk = client.recv(65536)
                if not chunk:
                    raise ConnectionError("the session closed without replying")
                line += chunk
        reply = json.loads(line)
    except (OSError, ValueError) as error:
        raise RunFailure(f"`{command}`: {error}") from error
    if reply.get("ok") is not True:
        raise RunFailure(f"`{command}` failed: {reply.get('error')}")
    return reply


def is_count(value):
    return isinstance(value, int) and not isinstance(value, bool)


class Sampler:
    """Reads `state`, checks the run is still the same live one, and logs it."""

    def __init__(self, session, log, ceiling):
        self.session = session
        self.log = log
        self.ceiling = ceiling
        self.started = time.monotonic()
        self.samples = []
        self.last_time = self.started

    def elapsed(self):
        return time.monotonic() - self.started

    def take(self, label):
        name = f"sample {len(self.samples) + 1} ({label})"
        try:
            reply = request(self.session, "state")
        except RunFailure as error:
            raise RunFailure(f"{name}: {error}") from error
        for key in ("footprintBytes", "footprintPeakBytes"):
            if not is_count(reply.get(key)) or reply[key] <= 0:
                raise RunFailure(f"{name}: {key} is {reply.get(key)!r}, not a positive integer")
        if reply.get("screen") != "playing":
            raise RunFailure(f"{name}: screen is {reply.get('screen')!r}, not 'playing'")
        tick = reply.get("tick")
        previous = self.samples[-1] if self.samples else None
        if not is_count(tick):
            raise RunFailure(f"{name}: tick is {tick!r}, not an integer")
        if previous and tick <= previous["tick"]:
            raise RunFailure(f"{name}: tick {tick} did not advance past {previous['tick']}")
        seed = reply.get("seed")
        if seed is None or (previous and seed != previous["seed"]):
            raise RunFailure(f"{name}: seed is {seed!r}, not the run's seed")
        sample = {"label": label, "elapsedSeconds": round(self.elapsed(), 3), "screen": reply["screen"],
                  "tick": tick, "seed": seed, "footprintBytes": reply["footprintBytes"],
                  "footprintPeakBytes": reply["footprintPeakBytes"]}
        self.log.write(json.dumps(sample) + "\n")
        self.log.flush()
        self.samples.append(sample)
        self.last_time = time.monotonic()
        # Checked once the sample is on disk. It protects the machine; the 2 GB
        # limit is only reported.
        if sample["footprintBytes"] > self.ceiling:
            raise RunFailure(f"{name}: run stopped above the safety ceiling of {self.ceiling} bytes: "
                             f"footprintBytes is {sample['footprintBytes']}")
        return reply


def uptime():
    return subprocess.run(["uptime"], capture_output=True, text=True, check=True).stdout.strip()


def pick_listed_material(session):
    """Selects water, else sand, if the material picker lists it; returns its tag."""
    request(session, "key q")
    tags = {element["tag"] for element in request(session, "ui")["elements"]}
    chosen = next((tag for tag in MATERIAL_TAGS if tag in tags), None)
    if chosen is not None:
        request(session, f"click-tag {chosen}")
    request(session, "key q")
    return chosen


def choose_material(session):
    """Selects water, else sand, from the material picker; returns its tag.

    The picker lists only materials seen on screen. A spawn showing neither gets
    one paint cycle of sand, the default brush, before a second look.
    """
    chosen = pick_listed_material(session)
    if chosen is None:
        state = request(session, "state")
        paint_cycle(session, state["width"], state["height"])
        request(session, "wait 1000")
        chosen = pick_listed_material(session)
    if chosen is None:
        raise RunFailure("no water or sand discovered")
    return chosen


def paint_cycle(session, width, height):
    """Holds the left button along each stroke, with a pause between them."""
    started = time.monotonic()
    y = round(height * STROKE_Y)
    for index, (left, right) in enumerate(STROKES):
        if index:
            request(session, "wait 1000")
        request(session, f"drag {round(width * left)} {y} {round(width * right)} {y} 1500")
    return started


def measure(options, session):
    log_path = os.path.join(options.out, "footprint.jsonl")
    start_uptime = uptime()
    material = choose_material(session)
    interval = min(MAX_INTERVAL_SECONDS, options.interval)
    with open(log_path, "w", encoding="utf-8") as log:
        sampler = Sampler(session, log, options.ceiling_bytes)
        request(session, "capture footprint-start")
        state = sampler.take("start")
        width, height = state["width"], state["height"]
        first_cycle = True
        while sampler.elapsed() < options.seconds:
            cycle_start = paint_cycle(session, width, height)
            if first_cycle:
                request(session, "capture footprint-first-cycle")
                first_cycle = False
            while True:
                left = options.seconds - sampler.elapsed()
                # The end sample follows at once, too soon for another tick.
                if left > END_MARGIN_SECONDS and time.monotonic() - sampler.last_time >= interval:
                    sampler.take("sample")
                remaining = min(cycle_start + CYCLE_SECONDS - time.monotonic(),
                                options.seconds - sampler.elapsed())
                if remaining <= 0:
                    break
                due = sampler.last_time + interval - time.monotonic()
                time.sleep(min(remaining, due) if due > 0 else remaining)
        sampler.take("end")
        request(session, "capture footprint-end")
    first, last = sampler.samples[0], sampler.samples[-1]
    max_current = max(sample["footprintBytes"] for sample in sampler.samples)
    max_peak = max(sample["footprintPeakBytes"] for sample in sampler.samples)
    return {"state": options.state, "app": options.app, "pid": session["pid"], "seed": first["seed"],
            "materialTag": material, "uptimeStart": start_uptime, "uptimeEnd": uptime(),
            "startBytes": first["footprintBytes"], "startPeakBytes": first["footprintPeakBytes"],
            "endBytes": last["footprintBytes"], "endPeakBytes": last["footprintPeakBytes"],
            "maxBytes": max_current, "maxPeakBytes": max_peak, "limitBytes": LIMIT_BYTES,
            "underLimit": max(max_current, max_peak) < LIMIT_BYTES}


def process_alive(pid):
    result = subprocess.run(["ps", "-o", "pid=", "-p", str(pid)], capture_output=True, text=True)
    return bool(result.stdout.strip())


def serves(pid, out):
    """True while the command line of `pid` names this --out."""
    result = subprocess.run(["ps", "-ww", "-o", "command=", "-p", str(pid)], capture_output=True, text=True)
    return f"--headless --out {out} --serve" in result.stdout


def stop(out, pid):
    """Stops the session and confirms its process is gone."""
    try:
        subprocess.run([sys.executable, HEADLESS, "stop", "--out", out], stdout=subprocess.DEVNULL,
                       timeout=STOP_TIMEOUT_SECONDS)
    except subprocess.TimeoutExpired:
        if pid is not None and serves(pid, out):
            os.kill(pid, signal.SIGKILL)
    if pid is None:
        return
    deadline = time.monotonic() + 5
    while process_alive(pid):
        if time.monotonic() >= deadline:
            raise RunFailure(f"pid {pid} is still running after stop")
        time.sleep(0.1)


def session_file(out):
    try:
        with open(os.path.join(out, "session.json"), encoding="utf-8") as handle:
            return json.load(handle)
    except FileNotFoundError:
        return None


def parse_arguments():
    parser = UsageParser(prog="footprint-run.py", description=__doc__,
                         formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("state", choices=STATES)
    parser.add_argument("--out", required=True)
    parser.add_argument("--app", default=DEFAULT_BINARY)
    parser.add_argument("--seconds", type=int, default=420)
    parser.add_argument("--interval", type=int, default=30)
    parser.add_argument("--goto-timeout", type=float, default=GOTO_TIMEOUT_SECONDS)
    parser.add_argument("--request-timeout", type=float, default=REQUEST_TIMEOUT_SECONDS)
    parser.add_argument("--ceiling-bytes", type=int, default=CEILING_BYTES)
    options = parser.parse_args()
    if not 1 <= options.interval <= MAX_INTERVAL_SECONDS:
        parser.error(f"--interval must be 1...{MAX_INTERVAL_SECONDS}")
    options.out = os.path.abspath(options.out)
    options.app = os.path.abspath(options.app)
    return options


def describe(error):
    """A RunFailure's message; anything unforeseen also names its type."""
    return str(error) if isinstance(error, RunFailure) else repr(error)


def main():
    options = parse_arguments()

    starting = False
    interrupts = []

    def ignore_signals():
        for number in (signal.SIGINT, signal.SIGTERM):
            signal.signal(number, signal.SIG_IGN)

    def interrupted(number, _frame):
        # A second signal must not cut the cleanup short.
        ignore_signals()
        interrupts.append(f"interrupted by signal {number}")
        # While starting, stopping waits: the app may not be stoppable yet.
        if not starting:
            raise RunFailure(interrupts[0])

    for number in (signal.SIGINT, signal.SIGTERM):
        signal.signal(number, interrupted)

    # A folder that already holds a run belongs to whoever started it.
    if os.path.exists(os.path.join(options.out, "trace.jsonl")):
        sys.exit(f"footprint-run: {options.out} already holds a run; use a new --out folder")

    session = None
    summary = None
    failures = []
    try:
        starting = True
        # Its own session, so a Ctrl-C does not leave the app half started.
        try:
            started = subprocess.run([sys.executable, HEADLESS, "goto", options.state, "--out", options.out,
                                      "--app", options.app, "--idle-timeout", "120"],
                                     capture_output=True, text=True, start_new_session=True,
                                     timeout=options.goto_timeout)
        except subprocess.TimeoutExpired as error:
            # The app has its own session and outlives `goto`; the cleanup
            # below stops it from session.json.
            raise RunFailure(f"goto {options.state} did not finish within {options.goto_timeout:g} s") from error
        finally:
            starting = False
        if interrupts:
            raise RunFailure(interrupts[0])
        if started.returncode != 0:
            raise RunFailure(f"goto {options.state} failed: {started.stderr.strip()}")
        session = session_file(options.out)
        if session is None:
            raise RunFailure(f"no session.json in {options.out}")
        session["timeout"] = options.request_timeout
        summary = measure(options, session)
        # The measurement is complete: a late signal must not discard it.
        ignore_signals()
    except Exception as error:
        failures.append(describe(error))
    finally:
        ignore_signals()
        try:
            current = session or session_file(options.out)
            if current is not None:
                stop(options.out, current["pid"])
        except Exception as error:
            failures.append(describe(error))
    if failures:
        sys.exit("footprint-run: " + "; ".join(failures))
    with open(os.path.join(options.out, "footprint-summary.json"), "w", encoding="utf-8") as handle:
        json.dump(summary, handle)
        handle.write("\n")
    print(json.dumps(summary))


if __name__ == "__main__":
    main()
