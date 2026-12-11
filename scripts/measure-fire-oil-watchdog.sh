#!/bin/sh
# scripts/measure-fire-oil-watchdog.sh
# Measures the two 10 000-tick watchdog scenes (fire over oil, idle cave): thread
# and process CPU time, core placement, scheduling priority, load and the work
# done. The probe exists only in a `git archive HEAD` copy under
# .goal/watchdog/src; the worktree's Sources/ and Tests/ are never touched.
# Run `help` for usage.

set -eu

SCRIPT=scripts/measure-fire-oil-watchdog.sh
ROOT=$(cd "$(dirname "$0")/.." && pwd)
W=${MEASURE_ROOT:-$ROOT/.goal/watchdog}
LEDGER=$W/runs/ledger.tsv
RUN_CAP=5
RUN_FAILED=10
TICKS=${MEASURE_TICKS:-10000}
TESTS=Tests/SimulationCoreTests/HeadlessWatchdogTests.swift
PROBE=Tests/SimulationCoreTests/WatchdogProbeTests.swift
SIMULATION=Sources/SimulationCore/Session/Simulation.swift
FIRE_TEST=SimulationCoreTests.WatchdogProbeTests/testFireOverOilProbe
IDLE_TEST=SimulationCoreTests.WatchdogProbeTests/testIdleCaveProbe
ROWS='fire-default:fire idle-default:idle parallel:fire parallel:idle fire-background:fire idle-background:idle'
FAILED=0

usage() {
    cat <<EOF
usage: sh $SCRIPT <command>

  prepare      copy HEAD into .goal/watchdog/src, add the probe, build, 100-tick smoke run
  default      fire-default, idle-default, parallel (run from a normal terminal)
  background   fire-background, idle-background (under taskpolicy -b)
  fire-default | idle-default | parallel | fire-background | idle-background
  profile      sample the fire scene over 5000 ticks (not a measurement)
  table        markdown tables from the records
  help

MEASURE_TICKS unset or 10000 is a real run: results in .goal/watchdog/runs/, each
condition once, at most $RUN_CAP runs (runs/ledger.tsv). A value from 20 to 5000 is
validation: results in .goal/watchdog/validate-<ticks>/, no cap, and
MEASURE_ALLOW_THROTTLED=1 allows a throttled shell. MEASURE_ROOT (test only)
replaces .goal/watchdog to check refusals; no real run starts under it.

The prepared copy belongs to one HEAD and one version of this script. When either
differs, a run prepares again; a real run refuses instead once the ledger has a
line, so change neither between real runs. A run waits for its heavy slot before
the ledger line is written. runs/.lock allows one real invocation at a time.
default and background skip conditions already in the ledger.

exit: 1 a run failed, 2 usage, 3 throttled, 4 refused: condition already run, cap
reached, stale copy or another real invocation
EOF
}

die() {
    printf 'error: %s\n' "$1" >&2
    exit "${2:-1}"
}

case $TICKS in '' | *[!0-9]*) die "MEASURE_TICKS must be an integer" 2 ;; esac
if [ "$TICKS" -eq 10000 ]; then
    MODE=real
    RESULTS=$W/runs
    [ -z "${MEASURE_ALLOW_THROTTLED:-}" ] || die "MEASURE_ALLOW_THROTTLED is for validation only" 2
else
    [ "$TICKS" -ge 20 ] && [ "$TICKS" -le 5000 ] || die "validation MEASURE_TICKS must be 20 to 5000" 2
    MODE=validation
    RESULTS=$W/validate-$TICKS
fi

utc_now() {
    date -u +%Y-%m-%dT%H:%M:%SZ
}

load_now() {
    sysctl -n vm.loadavg 2>/dev/null | tr -d '{}' | awk '{print $1" "$2" "$3}'
}

shell_priority() {
    ps -o pri= -p $$ | tr -d ' '
}

# field <record> <key>: the value, empty when the record or the key is missing.
field() {
    sed -n "s/^$2=//p" "$1" 2>/dev/null | head -n 1
}

require_default_priority() {
    priority=$(shell_priority)
    if [ "$priority" -ge 31 ] || [ "${MEASURE_ALLOW_THROTTLED:-}" = 1 ]; then return 0; fi
    printf 'refused: this shell runs at scheduling priority %s, below 31 (throttled).\n' "$priority" >&2
    printf 'Run the default conditions from a normal terminal: sh %s default\n' "$SCRIPT" >&2
    exit 3
}

refuse_test_root() {
    if [ "$MODE" = real ] && [ -n "${MEASURE_ROOT:-}" ]; then
        die "MEASURE_ROOT is test only; no real run starts under it" 2
    fi
}

# The heavy-slot wrapper, found as scripts/run-unit-tests.py finds it; empty means no queue.
slot_wrapper() {
    if [ -n "${NOIRPX_SLOT_WRAPPER+set}" ]; then
        [ -z "$NOIRPX_SLOT_WRAPPER" ] || [ -x "$NOIRPX_SLOT_WRAPPER" ] ||
            die "NOIRPX_SLOT_WRAPPER is not executable: $NOIRPX_SLOT_WRAPPER"
        printf '%s' "$NOIRPX_SLOT_WRAPPER"
        return 0
    fi
    installed=$HOME/.config/opencode/skills/noirpx-loop-v2/scripts/with-slot.sh
    [ ! -x "$installed" ] || printf '%s' "$installed"
}

# Holds a machine-wide heavy slot for a build, as scripts/run-unit-tests.py does for runs.
heavy() {
    wrapper=$(slot_wrapper) || return
    if [ -n "$wrapper" ]; then "$wrapper" heavy 2 "$@"; else "$@"; fi
}

head_sha_now() {
    git -C "$ROOT" rev-parse HEAD
}

probe_sha_now() {
    shasum -a 256 "$ROOT/$SCRIPT" | cut -d ' ' -f 1
}

# One real invocation at a time touches the copy and the ledger.
lock_runs() {
    [ "$MODE" = real ] || return 0
    mkdir -p "$W/runs"
    mkdir "$W/runs/.lock" 2>/dev/null ||
        die "locked by another real invocation: $W/runs/.lock (if none is running, it is stale: remove that directory)" 4
    trap 'rmdir "$W/runs/.lock"' EXIT
    trap 'exit 143' TERM
    trap 'exit 130' INT
    trap 'exit 129' HUP
}

unlock_runs() {
    [ "$MODE" = real ] || return 0
    rmdir "$W/runs/.lock"
    trap - EXIT TERM INT HUP
}

# run_probe <dir> <ticks> <command...>: run in the copy, probe records and log into <dir>.
run_probe() {
    probe_dir=$1
    probe_ticks=$2
    shift 2
    (cd "$W/src" && exec env NOIRPX_WATCHDOG_PROBE_DIR="$probe_dir" \
        NOIRPX_WATCHDOG_PROBE_TICKS="$probe_ticks" "$@" > "$probe_dir/runner.log" 2>&1)
}

write_probe() {
    cat > "$W/src/$PROBE" <<'SWIFT'
@testable import SimulationCore
import Darwin
import Foundation
import XCTest

/// Probe only: the scenes of the two 10 000-tick watchdog tests, with CPU time,
/// core placement, scheduling priority, load and work counters in a record.
final class WatchdogProbeTests: XCTestCase {
    /// Scene, region and per-tick clock of `HeadlessWatchdogTests.runFireOverOilScene`.
    func testFireOverOilProbe() throws {
        let probe = try Probe(scene: "fire")
        var sim = Simulation(seed: 1003)
        let startTick = sim.currentTick
        let xRange = -25...24
        for y in -32..<0 {
            for x in xRange {
                try sim.enqueue(SimulationCommand(
                    tick: 1, position: CellPosition(x: x, y: y), material: .oil))
            }
        }
        for x in xRange {
            try sim.enqueue(SimulationCommand(
                tick: 1, position: CellPosition(x: x, y: 0), material: .fire))
        }
        try sim.advance()

        let activeChunks = ChunkRegion(x: -4...3, y: -3...1)
        var checkpoints: Set<Int> = [50, 100, probe.firstCheckpoint, probe.ticks]
        for t in stride(from: 1_000, through: 10_000, by: 1_000) {
            checkpoints.insert(t)
        }
        var maxTickNs: UInt64 = 0
        var totalNs: UInt64 = 0
        var checkFailed = "none"
        var meter = ProbeMeter()

        try probe.begin()
        meter.resume()
        for tick in 2...probe.ticks {
            let tickStart = threadCPUNanos()
            try sim.advance(activeChunks: activeChunks)
            let tickNs = threadCPUNanos() - tickStart
            maxTickNs = max(maxTickNs, tickNs)
            totalNs += tickNs

            guard checkpoints.contains(tick) else { continue }
            meter.pause()
            probe.sampleOthers()
            var occupied = 0
            var oil = 0
            var fire = 0
            for chunk in sim.snapshot.fullChunks {
                for cell in chunk.cells {
                    if cell != .empty { occupied += 1 }
                    if cell == .oil { oil += 1 }
                    if cell == .fire { fire += 1 }
                }
            }
            // Fire burns until tick 32.
            if tick > 32 {
                XCTAssertEqual(occupied, 1600, "tick \(tick): occupied count")
                XCTAssertEqual(oil, 1600, "tick \(tick): oil count")
                XCTAssertEqual(fire, 0, "tick \(tick): fire count")
                if checkFailed == "none", occupied != 1600 || oil != 1600 || fire != 0 {
                    checkFailed = "\(tick)"
                }
            }
            if tick == probe.firstCheckpoint {
                probe.recordWork("c1", sim, digest: sim.snapshot.digest, region: activeChunks)
            }
            if tick == probe.ticks {
                probe.recordWork("c2", sim, digest: sim.snapshot.digest, region: activeChunks)
            }
            meter.resume()
        }
        meter.pause()

        probe.add("check_failed", checkFailed)
        probe.add("max_tick_ms", Double(maxTickNs) / 1e6)
        probe.add("outcome", "NA")
        probe.add("level_complete", "NA")
        try probe.finish(meter, threadNs: totalNs, loopIterations: probe.ticks - 1,
                         advanceCalls: probe.ticks - 1, startTick: startTick, endTick: sim.currentTick)
    }

    /// Scene and loop of `testTenThousandTicksIdleCaveCompletes`.
    func testIdleCaveProbe() throws {
        let probe = try Probe(scene: "idle")
        var run = try CaveRun(seed: 1, width: 256, height: 128)
        let startTick = run.simulation.currentTick
        var advanceCalls = 0
        var meter = ProbeMeter()

        try probe.begin()
        meter.resume()
        for iteration in 1...probe.ticks where run.outcome == .playing {
            try run.advance(horizontal: 0, jump: false)
            advanceCalls += 1
            if iteration % probe.firstCheckpoint == 0 {
                meter.pause()
                probe.sampleOthers()
                if iteration == probe.firstCheckpoint {
                    probe.recordWork("c1", run.simulation, digest: run.sessionDigest, region: nil)
                }
                meter.resume()
            }
        }
        meter.pause()

        probe.recordWork("c2", run.simulation, digest: run.sessionDigest, region: nil)
        probe.add("check_failed", "none")
        probe.add("outcome", run.outcome)
        probe.add("level_complete", run.isLevelComplete)
        try probe.finish(meter, threadNs: meter.threadNs, loopIterations: probe.ticks,
                         advanceCalls: advanceCalls, startTick: startTick,
                         endTick: run.simulation.currentTick)
    }
}

private enum ProbeError: Error {
    case invalidTicks(String)
}

private func threadCPUNanos() -> UInt64 {
    let ns = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    if ns == 0 { fatalError("clock_gettime_nsec_np returned 0") }
    return ns
}

/// Process totals: CPU time, P-core CPU time (both in mach units), instructions,
/// P-core instructions, cycles, P-core cycles.
private func processCounters() -> [UInt64] {
    var info = rusage_info_v6()
    let status = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(getpid(), RUSAGE_INFO_V6, $0)
        }
    }
    precondition(status == 0, "proc_pid_rusage failed")
    return [info.ri_user_time + info.ri_system_time, info.ri_user_ptime + info.ri_system_ptime,
            info.ri_instructions, info.ri_pinstructions, info.ri_cycles, info.ri_pcycles]
}

/// Sums thread CPU time, wall time and process counters over the timed segments.
private struct ProbeMeter {
    private(set) var threadNs: UInt64 = 0
    private(set) var wallNs: UInt64 = 0
    private(set) var totals = [UInt64](repeating: 0, count: 6)
    private var startThreadNs: UInt64 = 0
    private var startWallNs: UInt64 = 0
    private var startTotals: [UInt64] = []

    mutating func resume() {
        startTotals = processCounters()
        startWallNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        startThreadNs = threadCPUNanos()
    }

    mutating func pause() {
        threadNs += threadCPUNanos() - startThreadNs
        wallNs += clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - startWallNs
        let now = processCounters()
        for index in totals.indices {
            totals[index] += now[index] - startTotals[index]
        }
    }
}

private struct Priority {
    let darwinProcess: Int32
    let darwinThread: Int32
    /// Scheduled priority; it decays under load, so it never decides the label.
    let current: Int32
    let base: Int32

    var isBackground: Bool { darwinProcess != 0 || darwinThread != 0 || base <= 4 }

    static func now() -> Priority {
        errno = 0
        let darwinProcess = getpriority(PRIO_DARWIN_PROCESS, id_t(getpid()))
        precondition(errno == 0, "getpriority of the process failed")
        let darwinThread = getpriority(PRIO_DARWIN_THREAD, 0)
        precondition(errno == 0, "getpriority of the thread failed")
        var threadID: UInt64 = 0
        precondition(pthread_threadid_np(nil, &threadID) == 0, "pthread_threadid_np failed")
        var info = proc_threadinfo()
        let size = Int32(MemoryLayout<proc_threadinfo>.size)
        let read = proc_pidinfo(getpid(), PROC_PIDTHREADID64INFO, threadID, &info, size)
        precondition(read == size, "proc_pidinfo of the thread failed")
        return Priority(darwinProcess: darwinProcess, darwinThread: darwinThread,
                        current: info.pth_curpri, base: info.pth_priority)
    }
}

private func loadAverage() -> String {
    var loads = [Double](repeating: 0, count: 3)
    precondition(getloadavg(&loads, 3) == 3, "getloadavg failed")
    return loads.map { String(format: "%.2f", $0) }.joined(separator: " ")
}

/// Test and build processes that are not children of this run's test runner.
private func otherBuilds() -> [String] {
    var pids = [pid_t](repeating: 0, count: 16_384)
    let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
    precondition(count > 0, "proc_listallpids failed")
    var found: [String] = []
    for pid in pids.prefix(Int(count)) where pid != getpid() {
        var buffer = [CChar](repeating: 0, count: 64)
        guard proc_name(pid, &buffer, 64) > 0 else { continue }
        let name = buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
        guard ["xctest", "swiftpm-testing-helper", "swift-build", "swift-test", "swift-frontend",
               "xcodebuild", "clang", "ld"].contains(name) else { continue }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        if proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
           info.pbi_ppid == UInt32(getppid()) {
            continue
        }
        found.append("\(name):\(pid)")
    }
    return found
}

private func listed(_ found: [String]) -> String {
    found.isEmpty ? "none" : found.joined(separator: ",")
}

private final class Probe {
    let scene: String
    let directory: String
    let ticks: Int
    var firstCheckpoint: Int { ticks / 10 }
    private var lines: [String] = []
    private var startPriority = Priority(darwinProcess: 0, darwinThread: 0, current: 0, base: 0)
    private var othersDuring: Set<String> = []

    init(scene: String) throws {
        let environment = ProcessInfo.processInfo.environment
        guard let directory = environment["NOIRPX_WATCHDOG_PROBE_DIR"] else {
            throw XCTSkip("NOIRPX_WATCHDOG_PROBE_DIR is not set")
        }
        let value = environment["NOIRPX_WATCHDOG_PROBE_TICKS"] ?? "10000"
        guard let ticks = Int(value), ticks >= 20 else { throw ProbeError.invalidTicks(value) }
        self.scene = scene
        self.directory = directory
        self.ticks = ticks
    }

    func add(_ key: String, _ value: Any) {
        lines.append("\(key)=\(value)")
    }

    /// Everything read before the timed region.
    func begin() throws {
        add("scene", scene)
        add("mode", ticks == 10_000 ? "real" : "validation")
        add("ticks_requested", ticks)
        add("others_start", listed(otherBuilds()))
        add("load_start", loadAverage())
        startPriority = Priority.now()
        try "\(getpid())\n".write(toFile: "\(directory)/\(scene).pid", atomically: true, encoding: .utf8)
    }

    /// Builds and tests seen at a checkpoint, read outside the meter.
    func sampleOthers() {
        othersDuring.formUnion(otherBuilds())
    }

    /// The work state at a checkpoint, read outside the meter.
    func recordWork(_ suffix: String, _ simulation: Simulation, digest: UInt64, region: ChunkRegion?) {
        var oil = 0
        for chunk in simulation.snapshot.fullChunks where region?.contains(chunk.position) ?? true {
            for cell in chunk.cells where cell == .oil { oil += 1 }
        }
        let oilActs = MaterialBehavior.acts(for: .oil)
        add("tick_\(suffix)", simulation.currentTick)
        add("digest_\(suffix)", String(digest, radix: 16))
        add("active_chunks_\(suffix)", simulation.watchdogProbeActiveChunkCount(in: region))
        add("oil_cells_\(suffix)", oil)
        add("oil_acts_\(suffix)", oilActs)
        add("acting_oil_\(suffix)", oilActs ? oil : 0)
        add("acting_cells_\(suffix)", simulation.actingCellCount(in: region))
    }

    func finish(_ meter: ProbeMeter, threadNs: UInt64, loopIterations: Int, advanceCalls: Int,
                startTick: UInt64, endTick: UInt64) throws {
        let endPriority = Priority.now()
        add("load_end", loadAverage())
        add("others_during", listed(othersDuring.sorted()))
        add("others_end", listed(otherBuilds()))
        let background = startPriority.isBackground || endPriority.isBackground
        add("priority_label", background ? "background" : "default")
        for (suffix, priority) in [("start", startPriority), ("end", endPriority)] {
            add("darwinbg_process_\(suffix)", priority.darwinProcess)
            add("darwinbg_thread_\(suffix)", priority.darwinThread)
            add("pth_curpri_\(suffix)", priority.current)
            add("pth_priority_\(suffix)", priority.base)
        }

        var timebase = mach_timebase_info_data_t()
        precondition(mach_timebase_info(&timebase) == KERN_SUCCESS, "mach_timebase_info failed")
        add("timebase", "\(timebase.numer)/\(timebase.denom)")
        func milliseconds(_ units: UInt64) -> Double {
            Double(units) * Double(timebase.numer) / Double(timebase.denom) / 1e6
        }
        func ratio(_ numerator: Double, _ denominator: Double) -> String {
            denominator > 0 ? String(format: "%.4f", numerator / denominator) : "NA"
        }
        let totals = meter.totals
        let threadMs = Double(threadNs) / 1e6
        let processMs = milliseconds(totals[0])
        let pMs = milliseconds(totals[1])
        let eMs = processMs - pMs
        add("thread_cpu_ms", threadMs)
        add("proc_cpu_ms", processMs)
        add("p_cpu_ms", pMs)
        add("e_cpu_ms", eMs)
        add("p_share", ratio(pMs, processMs))
        add("instructions", totals[2])
        add("p_instructions", totals[3])
        add("cycles", totals[4])
        add("p_cycles", totals[5])
        add("p_ghz", ratio(Double(totals[5]), pMs * 1e6))
        add("e_ghz", ratio(Double(totals[4]) - Double(totals[5]), eMs * 1e6))
        add("proc_over_thread", ratio(processMs, threadMs))
        add("wall_ms", Double(meter.wallNs) / 1e6)
        add("loop_iterations", loopIterations)
        add("advance_calls", advanceCalls)
        add("sim_tick_start", startTick)
        add("sim_tick_end", endTick)
        add("ticks_completed", endTick - startTick)
        // The watchdog tests divide by the requested tick count, however many ticks ran.
        add("avg_ms_per_10000", ratio(threadMs, Double(ticks)))
        // Timed ticks only: the fire scene's first tick places the cells outside the meter.
        add("avg_ms_per_real_tick", ratio(threadMs, Double(advanceCalls)))
        try (lines.joined(separator: "\n") + "\n")
            .write(toFile: "\(directory)/\(scene).rec", atomically: true, encoding: .utf8)
    }
}
SWIFT
}

# The copy differs from HEAD by: the probe file, a chunk count the probe needs
# from private state, and the two original 10 000-tick tests renamed away so a
# full suite run does not run the same scenes twice.
patch_copy() {
    sed 's/func testTenThousandTicks/func disabledTenThousandTicks/' "$W/orig/$TESTS" > "$W/src/$TESTS"
    changed=$(diff "$W/orig/$TESTS" "$W/src/$TESTS" | grep -c '^>' || true)
    left=$(grep -c 'func testTenThousandTicks' "$W/src/$TESTS" || true)
    [ "$changed" -eq 2 ] && [ "$left" -eq 0 ] ||
        die "renaming the 10 000-tick tests changed $changed lines, $left left (expected 2 and 0)"
    cat >> "$W/src/$SIMULATION" <<'SWIFT'

extension Simulation {
    /// Probe only: chunks in `region` (all when nil) that the material passes take as sources.
    func watchdogProbeActiveChunkCount(in region: ChunkRegion?) -> Int {
        var count = 0
        for slot in allocatedSlots {
            guard let chunk = chunks[slot], chunk.actingCellCount > 0 || chunk.dirtyRect != nil else {
                continue
            }
            let position = ChunkPosition(x: worldRect.x.lowerBound + slot % worldRect.width,
                                         y: worldRect.y.lowerBound + slot / worldRect.width)
            if region?.contains(position) ?? true { count += 1 }
        }
        for (position, chunk) in overflowChunks
        where (chunk.actingCellCount > 0 || chunk.dirtyRect != nil) && (region?.contains(position) ?? true) {
            count += 1
        }
        return count
    }
}
SWIFT
    write_probe
    # git diff --no-index exits 1 when the files differ.
    (
        cd "$W"
        git diff --no-index "orig/$TESTS" "src/$TESTS" || [ $? -eq 1 ]
        git diff --no-index "orig/$SIMULATION" "src/$SIMULATION" || [ $? -eq 1 ]
        git diff --no-index /dev/null "src/$PROBE" || [ $? -eq 1 ]
    ) > "$W/copy-diff.patch"
}

prepare() {
    refuse_test_root
    head_sha=$(head_sha_now)
    probe_sha=$(probe_sha_now)
    if [ -s "$LEDGER" ] && { cut -f5 "$LEDGER" | grep -qvx "$head_sha" ||
        cut -f6 "$LEDGER" | grep -qvx "$probe_sha"; }; then
        die "$LEDGER holds runs of another HEAD or $SCRIPT; the copy is not rebuilt" 4
    fi
    rm -rf "$W/src" "$W/orig" "$W/src.sha" "$W/prepare"
    mkdir -p "$W/src" "$W/orig" "$W/prepare"
    git -C "$ROOT" archive "$head_sha" | tar -x -C "$W/src"
    git -C "$ROOT" archive "$head_sha" "$TESTS" "$SIMULATION" | tar -x -C "$W/orig"
    patch_copy
    heavy swift test list -c release --package-path "$W/src" --scratch-path "$W/build" \
        > "$W/prepare/build.log" 2>&1 || die "build failed: $W/prepare/build.log"
    printf 'build warnings: %s (%s)\n' "$(grep -c 'warning:' "$W/prepare/build.log" || true)" \
        "$W/prepare/build.log"
    run_probe "$W/prepare" 100 python3 scripts/run-unit-tests.py -c release \
        --scratch-path "$W/build" --jobs 1 --filter "$FIRE_TEST\$" ||
        die "smoke run failed: $W/prepare/runner.log"
    record=$W/prepare/fire.rec
    [ -f "$record" ] || die "smoke run wrote no record: $W/prepare/runner.log"
    printf 'smoke: priority_label=%s pth_curpri=%s/%s p_share=%s\n' "$(field "$record" priority_label)" \
        "$(field "$record" pth_curpri_start)" "$(field "$record" pth_curpri_end)" "$(field "$record" p_share)"
    printf 'head_sha=%s\nprobe_sha=%s\n' "$head_sha" "$probe_sha" > "$W/src.sha"
}

# Prepares when the copy is missing or belongs to another HEAD or script.
ensure_prepared() {
    if [ -f "$W/src.sha" ]; then
        if [ "$(field "$W/src.sha" head_sha)" = "$(head_sha_now)" ] &&
            [ "$(field "$W/src.sha" probe_sha)" = "$(probe_sha_now)" ]; then
            return 0
        fi
        if [ "$MODE" = real ] && [ -s "$LEDGER" ]; then
            die "the copy in $W/src is stale (HEAD or $SCRIPT changed) and $LEDGER holds runs; nothing run" 4
        fi
        printf 'the prepared copy is stale (HEAD or %s changed): preparing again\n' "$SCRIPT"
    fi
    prepare
}

# Make the runner start both probes first in the parallel run, as slow tests.
seed_timings() {
    timings=$W/build/noirpx-test-timings.tsv
    {
        grep -v 'WatchdogProbeTests/' "$timings" 2>/dev/null || true
        printf '60\t%s\n' "$FIRE_TEST" "$IDLE_TEST"
    } > "$timings.new"
    mv "$timings.new" "$timings"
}

ledger_line() {
    [ "$MODE" = real ] || return 0
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$condition" "$(utc_now)" "$1" "$2" "$source_sha" "$probe_sha" >> "$LEDGER"
}

already_run() {
    [ "$MODE" = real ] && [ -f "$LEDGER" ] && cut -f1 "$LEDGER" | grep -qx "$1"
}

# Refusals from the ledger: the condition is in it, or the cap is reached.
check_ledger() {
    [ "$MODE" = real ] && [ -f "$LEDGER" ] || return 0
    if already_run "$condition"; then die "$condition already has a run in $LEDGER" 4; fi
    [ "$(cut -f3 "$LEDGER" | grep -cx started)" -lt "$RUN_CAP" ] ||
        die "the cap of $RUN_CAP runs is reached in $LEDGER" 4
}

# Every refusal that precedes a run. Checked before queueing and again once the
# slot is held, because the wait can be hours.
admit() {
    case $condition in *-background) ;; *) require_default_priority ;; esac
    ensure_prepared
    check_ledger
    refuse_test_root
}

# Waits for the heavy slot first, so a run stopped in the queue leaves no ledger line.
run_condition() {
    condition=$1
    lock_runs
    admit
    set -- sh "$ROOT/$SCRIPT" _run "$condition"
    wrapper=$(slot_wrapper)
    if [ -n "$wrapper" ]; then
        # One heavy slot: a single-scene run starts only when nothing else holds one.
        case $condition in
            parallel) set -- "$wrapper" heavy 2 "$@" ;;
            *) set -- env NOIRPX_HEAVY_SLOTS=1 "$wrapper" heavy 1 "$@" ;;
        esac
    fi
    rc=0
    "$@" || rc=$?
    unlock_runs
    case $rc in
        0) ;;
        "$RUN_FAILED") FAILED=1 ;;
        *) exit "$rc" ;;
    esac
}

# Conditions in order, skipping those already in the ledger.
run_conditions() {
    for name in "$@"; do
        if already_run "$name"; then
            printf '%s: already run, see %s\n' "$name" "$LEDGER"
        else
            run_condition "$name"
        fi
    done
}

# The run itself, in the process that holds the slot; the test runner starts at once under it.
run_held() {
    condition=$1
    admit

    dir=$RESULTS/$condition
    [ "$MODE" = real ] || rm -rf "$dir"
    mkdir -p "$dir"
    set -- python3 scripts/run-unit-tests.py -c release --scratch-path "$W/build" --report "$dir/report.tsv"
    case $condition in
        fire-*) set -- "$@" --jobs 1 --filter "$FIRE_TEST\$" ;;
        idle-*) set -- "$@" --jobs 1 --filter "$IDLE_TEST\$" ;;
        parallel)
            set -- env NOIRPX_SLOW_TESTS=1 NOIRPX_BENCHMARK=1 "$@"
            seed_timings
            ;;
    esac
    case $condition in
        fire-*) scenes=fire ;;
        idle-*) scenes=idle ;;
        parallel) scenes='fire idle' ;;
    esac
    case $condition in *-background) set -- taskpolicy -b "$@" ;; esac

    source_sha=$(field "$W/src.sha" head_sha)
    probe_sha=$(field "$W/src.sha" probe_sha)
    {
        printf 'condition=%s\nmode=%s\nticks=%s\nsrc_sha=%s\nprobe_sha=%s\n' \
            "$condition" "$MODE" "$TICKS" "$source_sha" "$probe_sha"
        printf 'utc_start=%s\nloadavg_before=%s\nshell_pri=%s\n' "$(utc_now)" "$(load_now)" "$(shell_priority)"
        for level in 0 1; do
            printf 'perflevel%s=%s cpus=%s\n' "$level" "$(sysctl -n "hw.perflevel$level.name" 2>&1)" \
                "$(sysctl -n "hw.perflevel$level.logicalcpu" 2>&1)"
        done
        swift --version 2>&1
        pmset -g therm 2>&1
        pmset -g batt 2>&1
        printf 'command=NOIRPX_WATCHDOG_PROBE_DIR=%s NOIRPX_WATCHDOG_PROBE_TICKS=%s %s\n' "$dir" "$TICKS" "$*"
    } > "$dir/env.txt"

    ledger_line started -
    rc=0
    run_probe "$dir" "$TICKS" "$@" || rc=$?
    ledger_line done "$rc"
    printf '%s\n' "$rc" > "$dir/rc"
    [ "$rc" -eq 0 ] || FAILED=1

    alone=yes
    for scene in $scenes; do
        record=$dir/$scene.rec
        if [ ! -f "$record" ]; then
            printf '%s %s: rc=%s, no record (%s)\n' "$condition" "$scene" "$rc" "$dir/runner.log"
            alone=unknown
            FAILED=1
            continue
        fi
        grep '^others_' "$record" | sed "s/^/${scene}_/" >> "$dir/env.txt"
        [ "$(field "$record" others_start)$(field "$record" others_during)$(field "$record" others_end)" = \
            nonenonenone ] || alone=no
        printf '%s %s: rc=%s priority_label=%s thread_cpu_ms=%s proc_over_thread=%s p_share=%s\n' \
            "$condition" "$scene" "$rc" "$(field "$record" priority_label)" "$(field "$record" thread_cpu_ms)" \
            "$(field "$record" proc_over_thread)" "$(field "$record" p_share)"
    done
    printf 'utc_end=%s\nloadavg_after=%s\nalone=%s\nrc=%s\n' "$(utc_now)" "$(load_now)" "$alone" "$rc" \
        >> "$dir/env.txt"
}

profile() {
    refuse_test_root
    [ -f "$W/src.sha" ] || prepare
    dir=$W/profile
    mkdir -p "$dir"
    rm -f "$dir/fire.pid" "$dir/fire.rec" "$dir/sample.txt"
    run_probe "$dir" 5000 python3 scripts/run-unit-tests.py -c release --scratch-path "$W/build" \
        --jobs 1 --filter "$FIRE_TEST\$" &
    runner=$!
    while [ ! -f "$dir/fire.pid" ]; do
        kill -0 "$runner" 2>/dev/null || die "the run ended before the probe started: $dir/runner.log"
        sleep 1
    done
    sleep 1
    sampled=0
    /usr/bin/sample "$(cat "$dir/fire.pid")" 5 1 -file "$dir/sample.txt" > "$dir/sample.log" 2>&1 || sampled=$?
    wait "$runner" || die "the profiled run failed: $dir/runner.log"
    [ "$sampled" -eq 0 ] && [ -s "$dir/sample.txt" ] || die "sample could not attach: $dir/sample.log"
    printf 'profile: %s\n' "$dir/sample.txt"
}

# markdown <key suffix> <key>...: one row per condition and scene.
markdown() {
    suffix=$1
    shift
    printf '| condition | scene | rc | alone |'
    for key; do printf ' %s |' "$key"; done
    printf '\n|---|---|---|---|'
    for key; do printf '%s' '---|'; done
    printf '\n'
    for row in $ROWS; do
        dir=$RESULTS/${row%:*}
        rc=$(cat "$dir/rc" 2>/dev/null || true)
        alone=$(field "$dir/env.txt" alone)
        printf '| %s | %s | %s | %s |' "${row%:*}" "${row#*:}" "${rc:-missing}" "${alone:-missing}"
        for key; do
            value=$(field "$dir/${row#*:}.rec" "$key$suffix")
            printf ' %s |' "${value:-missing}"
        done
        printf '\n'
    done
}

table() {
    printf 'mode=%s ticks=%s records=%s\n' "$MODE" "$TICKS" "$RESULTS"
    if [ "$MODE" = real ] && [ -f "$LEDGER" ]; then
        printf '\nLedger (condition, utc, state, rc, source, probe):\n\n'
        cat "$LEDGER"
    fi
    printf '\nRuns:\n\n'
    markdown '' mode priority_label darwinbg_process_start darwinbg_thread_start pth_priority_start \
        pth_priority_end pth_curpri_start pth_curpri_end load_start load_end thread_cpu_ms proc_cpu_ms \
        proc_over_thread p_share p_ghz e_ghz instructions cycles wall_ms
    printf '\nTicks and averages:\n\n'
    markdown '' ticks_completed advance_calls outcome level_complete avg_ms_per_10000 \
        avg_ms_per_real_tick check_failed
    for checkpoint in c1 c2; do
        printf '\nEqual work at checkpoint %s:\n\n' "$checkpoint"
        markdown "_$checkpoint" tick digest active_chunks oil_cells oil_acts acting_oil acting_cells
    done
}

case ${1:-help} in
    help) usage ;;
    prepare)
        lock_runs
        prepare
        ;;
    fire-default | idle-default | parallel | fire-background | idle-background) run_condition "$1" ;;
    default)
        require_default_priority
        run_conditions fire-default idle-default parallel
        ;;
    background) run_conditions fire-background idle-background ;;
    # Internal: run_condition starts it under the slot wrapper.
    _run)
        run_held "${2:?_run needs a condition}"
        [ "$FAILED" -eq 0 ] || exit "$RUN_FAILED"
        ;;
    profile) profile ;;
    table) table ;;
    *)
        usage >&2
        exit 2
        ;;
esac
exit "$FAILED"
