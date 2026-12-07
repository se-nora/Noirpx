//
//  DevicePhasedBenchmarkTests.swift
//  iOSDeviceTests
//
//  On-device tick timing for scan and phased (1, 2, 4 workers) over
//  sand_avalanche, water_oil_pool, fire_oil_burn and cave_run, through public
//  SimulationCore API only. Runs only through the iOSDeviceTests scheme; see
//  docs/device-benchmark-procedure.md.
//
//  These workloads are not the SimBenchmark scenes: water and oil span 128
//  cells, the active regions are fixed, and cave_run has no following camera.
//  Compare rows from this file with each other, not with host `--phased` rows.
//

import XCTest
import SimulationCore
import Foundation

/// Thermal state as string.
private func thermalStateString() -> String {
    switch ProcessInfo.processInfo.thermalState {
    case .nominal: return "nominal"
    case .fair: return "fair"
    case .serious: return "serious"
    case .critical: return "critical"
    @unknown default: return "unknown"
    }
}

/// One measured run result.
private struct RunResult {
    let sceneName: String
    let mode: String        // "scan" or "phased"
    let workers: Int        // 0 for scan, 1/2/4 for phased
    let tickTimes: [UInt64] // microseconds per tick
    let digest: UInt64
    let thermalBefore: String
    let thermalAfter: String
}

extension RunResult {
    var p50: UInt64 {
        let sorted = tickTimes.sorted()
        return sorted[sorted.count / 2]
    }
    var p95: UInt64 {
        let sorted = tickTimes.sorted()
        let idx = Int(Double(sorted.count) * 0.95)
        return sorted[min(idx, sorted.count - 1)]
    }
}

/// Run a scene with the given schedule, return RunResult.
private func runScene(
    name: String,
    seed: UInt64,
    schedule: SimulationSchedule,
    workers: Int,
    ticks: Int,
    activeChunks: ChunkRegion?,
    prepare: (inout Simulation) throws -> Void,
    advance: (inout Simulation, ChunkRegion?) throws -> Void
) throws -> RunResult {
    var sim = Simulation(seed: seed, schedule: schedule)
    try prepare(&sim)

    // Warm-up: one tick (not measured)
    try advance(&sim, activeChunks)

    var times: [UInt64] = []
    times.reserveCapacity(ticks)
    let thermalBefore = thermalStateString()
    for _ in 0..<ticks {
        let start = DispatchTime.now().uptimeNanoseconds
        try advance(&sim, activeChunks)
        let end = DispatchTime.now().uptimeNanoseconds
        times.append((end - start) / 1_000) // ns → µs
    }
    let thermalAfter = thermalStateString()
    return RunResult(
        sceneName: name,
        mode: workers == 0 ? "scan" : "phased",
        workers: workers,
        tickTimes: times,
        digest: sim.snapshot.digest,
        thermalBefore: thermalBefore,
        thermalAfter: thermalAfter
    )
}

/// Run cave_run with the given schedule, using the scripted 600-tick input.
/// Note: host uses viewport.activeChunks centered on character each tick.
/// This test uses a fixed region covering the central cave area.
private func runCaveRun(
    schedule: SimulationSchedule,
    workers: Int,
    ticks: Int,
    activeChunks: ChunkRegion? = nil
) throws -> RunResult {
    var run = try CaveRun(seed: 42, width: 256, height: 128, schedule: schedule)
    var inputs = [BenchmarkInput]()
    inputs.reserveCapacity(600)
    // 0-119: walk right (1, false)
    inputs.append(contentsOf: repeatElement(BenchmarkInput(horizontal: 1, jump: false), count: 120))
    // 120-239: walk left (-1, false)
    inputs.append(contentsOf: repeatElement(BenchmarkInput(horizontal: -1, jump: false), count: 120))
    // 240-359: idle (0, false)
    inputs.append(contentsOf: repeatElement(BenchmarkInput(horizontal: 0, jump: false), count: 120))
    // 360-479: walk right (1, false)
    inputs.append(contentsOf: repeatElement(BenchmarkInput(horizontal: 1, jump: false), count: 120))
    // 480: jump (1, true)
    inputs.append(BenchmarkInput(horizontal: 1, jump: true))
    // 481-539: walk right (1, false)
    inputs.append(contentsOf: repeatElement(BenchmarkInput(horizontal: 1, jump: false), count: 59))
    // 540-599: idle (0, false)
    inputs.append(contentsOf: repeatElement(BenchmarkInput(horizontal: 0, jump: false), count: 60))
    precondition(inputs.count == 600)

    let thermalBefore = thermalStateString()
    var times: [UInt64] = []
    times.reserveCapacity(ticks)
    for i in 0..<ticks {
        let start = DispatchTime.now().uptimeNanoseconds
        let input = inputs[i % inputs.count]
        try run.advance(horizontal: input.horizontal, jump: input.jump, activeChunks: activeChunks)
        let end = DispatchTime.now().uptimeNanoseconds
        times.append((end - start) / 1_000)
    }
    let thermalAfter = thermalStateString()
    return RunResult(
        sceneName: "cave_run",
        mode: workers == 0 ? "scan" : "phased",
        workers: workers,
        tickTimes: times,
        digest: run.simulation.snapshot.digest,
        thermalBefore: thermalBefore,
        thermalAfter: thermalAfter
    )
}

/// One tick of the scripted cave_run input.
private struct BenchmarkInput {
    let horizontal: Int
    let jump: Bool
}

final class DevicePhasedBenchmarkTests: XCTestCase {
    let ticks = 600

    func testDevicePhasedBenchmark() throws {
        // Collect all results for summary printing.
        var allResults: [RunResult] = []

        // --- Dense scenes ---

        // sand_avalanche: seed 1001, sand column x 0..63 y -256..255 at tick 1.
        // Host viewport center (32, 0), longEdgeCells 200 → activeChunks ≈ x: -4...8, y: -3...3
        let sandActiveChunks = ChunkRegion(x: -4...8, y: -3...3)
        for workers in [0, 1, 2, 4] {
            let schedule = try scheduleFor(workers: workers)
            let result = try runScene(name: "sand_avalanche", seed: 1001, schedule: schedule, workers: workers, ticks: ticks, activeChunks: sandActiveChunks,
                prepare: { sim in
                    // Enqueue sand at tick 1
                    for y in -256..<256 {
                        for x in 0..<64 {
                            try sim.enqueue(SimulationCommand(
                                tick: 1,
                                position: CellPosition(x: x, y: y),
                                material: .sand
                            ))
                        }
                    }
                },
                advance: { sim, ac in try sim.advance(activeChunks: ac) }
            )
            allResults.append(result)
            print("THERMAL=\(result.thermalBefore)")
            print("THERMAL=\(result.thermalAfter)")
            print("SCENE=\(result.sceneName) MODE=\(result.mode) WORKERS=\(result.workers) TICKS=\(ticks) P50_TICK_US=\(result.p50) P95_TICK_US=\(result.p95) DIGEST=\(String(result.digest, radix: 16, uppercase: true))")
        }

        // water_oil_pool: seed 1002, oil y -128..-65, water y -64..-1.
        // Host viewport center (0, -64), longEdgeCells 200 → activeChunks ≈ x: -6...6, y: -7...-1
        let waterActiveChunks = ChunkRegion(x: -6...6, y: -7...(-1))
        for workers in [0, 1, 2, 4] {
            let schedule = try scheduleFor(workers: workers)
            let result = try runScene(name: "water_oil_pool", seed: 1002, schedule: schedule, workers: workers, ticks: ticks, activeChunks: waterActiveChunks,
                prepare: { sim in
                    // Use a reasonable active width; host uses viewport.activeChunks.
                    // Default worldRect is x:-8..7 chunks = 128 cells. Use -64..<64.
                    let xRange = -64..<64
                    for y in -128 ..< -64 {
                        for x in xRange {
                            try sim.enqueue(SimulationCommand(
                                tick: 1,
                                position: CellPosition(x: x, y: y),
                                material: .oil
                            ))
                        }
                    }
                    for y in -64..<0 {
                        for x in xRange {
                            try sim.enqueue(SimulationCommand(
                                tick: 1,
                                position: CellPosition(x: x, y: y),
                                material: .water
                            ))
                        }
                    }
                },
                advance: { sim, ac in try sim.advance(activeChunks: ac) }
            )
            allResults.append(result)
            print("THERMAL=\(result.thermalBefore)")
            print("THERMAL=\(result.thermalAfter)")
            print("SCENE=\(result.sceneName) MODE=\(result.mode) WORKERS=\(result.workers) TICKS=\(ticks) P50_TICK_US=\(result.p50) P95_TICK_US=\(result.p95) DIGEST=\(String(result.digest, radix: 16, uppercase: true))")
        }

        // fire_oil_burn: seed 1003, oil y -128..-1, fire y=0.
        // Host viewport center (0, -64), longEdgeCells 200 → activeChunks ≈ x: -6...6, y: -7...-1
        let fireActiveChunks = ChunkRegion(x: -6...6, y: -7...(-1))
        for workers in [0, 1, 2, 4] {
            let schedule = try scheduleFor(workers: workers)
            let result = try runScene(name: "fire_oil_burn", seed: 1003, schedule: schedule, workers: workers, ticks: ticks, activeChunks: fireActiveChunks,
                prepare: { sim in
                    let xRange = -64..<64
                    for y in -128..<0 {
                        for x in xRange {
                            try sim.enqueue(SimulationCommand(
                                tick: 1,
                                position: CellPosition(x: x, y: y),
                                material: .oil
                            ))
                        }
                    }
                    for x in xRange {
                        try sim.enqueue(SimulationCommand(
                            tick: 1,
                            position: CellPosition(x: x, y: 0),
                            material: .fire
                        ))
                    }
                },
                advance: { sim, ac in try sim.advance(activeChunks: ac) }
            )
            allResults.append(result)
            print("THERMAL=\(result.thermalBefore)")
            print("THERMAL=\(result.thermalAfter)")
            print("SCENE=\(result.sceneName) MODE=\(result.mode) WORKERS=\(result.workers) TICKS=\(ticks) P50_TICK_US=\(result.p50) P95_TICK_US=\(result.p95) DIGEST=\(String(result.digest, radix: 16, uppercase: true))")
        }

        // --- cave_run ---
        // Host viewport follows character (longEdgeCells 200 ≈ 13 chunks wide).
        // This harness keeps one fixed region over the 256x128 world instead:
        // chunks x -2...13, y -2...5.
        let caveActiveChunks = ChunkRegion(x: -2...13, y: -2...5)
        for workers in [0, 1, 2, 4] {
            let schedule = try scheduleFor(workers: workers)
            let result = try runCaveRun(schedule: schedule, workers: workers, ticks: ticks, activeChunks: caveActiveChunks)
            allResults.append(result)
            print("THERMAL=\(result.thermalBefore)")
            print("THERMAL=\(result.thermalAfter)")
            print("SCENE=\(result.sceneName) MODE=\(result.mode) WORKERS=\(result.workers) TICKS=\(ticks) P50_TICK_US=\(result.p50) P95_TICK_US=\(result.p95) DIGEST=\(String(result.digest, radix: 16, uppercase: true))")
        }

        // --- Summary lines per scene ---
        let scenes = ["sand_avalanche", "water_oil_pool", "fire_oil_burn", "cave_run"]
        for scene in scenes {
            let scan = allResults.first { $0.sceneName == scene && $0.workers == 0 }!
            let p1 = allResults.first { $0.sceneName == scene && $0.workers == 1 }!
            let p2 = allResults.first { $0.sceneName == scene && $0.workers == 2 }!
            let p4 = allResults.first { $0.sceneName == scene && $0.workers == 4 }!

            let digestsMatch = p1.digest == p2.digest && p2.digest == p4.digest
            XCTAssertTrue(digestsMatch, "\(scene): phased digests differ between worker counts")
            // Prints 0.00 for a zero denominator; the host `formattedRatio` divides by 1.
            func ratio(_ n: UInt64, _ d: UInt64) -> String {
                guard d > 0 else { return "0.00" }
                return String(format: "%.2f", Double(n) / Double(d))
            }
            print("SCENE=\(scene) SPEEDUP_P1_OVER_P2=\(ratio(p1.p50, p2.p50)) " +
                  "SPEEDUP_P1_OVER_P4=\(ratio(p1.p50, p4.p50)) " +
                  "SCAN_OVER_P1=\(ratio(scan.p50, p1.p50)) " +
                  "SCAN_OVER_P2=\(ratio(scan.p50, p2.p50)) " +
                  "SCAN_OVER_P4=\(ratio(scan.p50, p4.p50)) " +
                  "PHASED_DIGEST_MATCH=\(digestsMatch ? "yes" : "no")")
        }
    }

    private func scheduleFor(workers: Int) throws -> SimulationSchedule {
        if workers == 0 {
            return .scan
        }
        return try .phased(workers: workers)
    }
}