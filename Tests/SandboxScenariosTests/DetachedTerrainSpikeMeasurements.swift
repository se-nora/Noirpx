import Darwin
import Foundation
import GamePresentation
@testable import SimulationCore
import WorldTestSupport

// MARK: - Timings

extension SpikeOption: Encodable {}

/// Milliseconds, picked from the sorted samples as `SimBenchmark` does.
struct SpikePercentiles: Encodable {
    let p50: Double
    let p95: Double
    let maximum: Double

    init(nanoseconds: [UInt64]) {
        precondition(!nanoseconds.isEmpty, "Percentiles need samples")
        let sorted = nanoseconds.sorted().map { Double($0) / 1_000_000 }
        p50 = sorted[sorted.count / 2]
        p95 = sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.95))]
        maximum = sorted[sorted.count - 1]
    }

    var text: String { String(format: "%.3f/%.3f", p50, p95) }
}

enum SpikeTimingColumn: String, CaseIterable {
    case advance, firstSnapshot, collect, search, option, secondSnapshot
    /// What the option adds to a tick: collect, search and option.
    case added
    /// `added` and the second snapshot, which only the prototype takes.
    case addedWithSecondSnapshot

    func nanoseconds(in times: SpikePhaseTimes) -> UInt64 {
        switch self {
        case .advance: times.advance
        case .firstSnapshot: times.firstSnapshot
        case .collect: times.collect
        case .search: times.search
        case .option: times.option
        case .secondSnapshot: times.secondSnapshot
        case .added: times.collect + times.search + times.option
        case .addedWithSecondSnapshot: times.collect + times.search + times.option + times.secondSnapshot
        }
    }
}

/// One option, worker count and pair of limits under measurement.
struct SpikeArm: Equatable {
    let option: SpikeOption
    let workers: Int
    let limits: SpikeSearchLimits
}

struct SpikeTimingRow: Encodable {
    let option: SpikeOption
    let workers: Int
    let limits: SpikeSearchLimits
    let samples: Int
    /// By `SpikeTimingColumn` name.
    let milliseconds: [String: SpikePercentiles]
    /// `advance` minus that of `staysFloating` on as many workers: the effect
    /// of the option's writes on the next tick.
    let advanceDifferenceP50: Double
    let advanceDifferenceP95: Double

    subscript(_ column: SpikeTimingColumn) -> SpikePercentiles {
        guard let percentiles = milliseconds[column.rawValue] else {
            preconditionFailure("Every row holds every column")
        }
        return percentiles
    }

    /// One row per arm. `samples` holds each arm's steps in the order of `arms`.
    static func rows(arms: [SpikeArm], samples: [[SpikePhaseTimes]]) -> [SpikeTimingRow] {
        func percentiles(_ column: SpikeTimingColumn, _ arm: Int) -> SpikePercentiles {
            SpikePercentiles(nanoseconds: samples[arm].map(column.nanoseconds))
        }
        return arms.indices.map { index in
            let arm = arms[index]
            guard let baseline = arms.firstIndex(where: { $0.option == .staysFloating && $0.workers == arm.workers })
            else { preconditionFailure("Every worker count has a baseline") }
            let columns = SpikeTimingColumn.allCases.map { ($0.rawValue, percentiles($0, index)) }
            let advance = percentiles(.advance, index)
            let baselineAdvance = percentiles(.advance, baseline)
            return SpikeTimingRow(
                option: arm.option, workers: arm.workers, limits: arm.limits, samples: samples[index].count,
                milliseconds: Dictionary(uniqueKeysWithValues: columns),
                advanceDifferenceP50: advance.p50 - baselineAdvance.p50,
                advanceDifferenceP95: advance.p95 - baselineAdvance.p95)
        }
    }

    static func printTable(_ title: String, _ rows: [SpikeTimingRow]) {
        SpikeTable.print(
            title + " (milliseconds, p50/p95; advance difference = effect of the option's writes on the next tick)",
            header: ["option", "workers", "cap", "budget", "samples"] + SpikeTimingColumn.allCases.map(\.rawValue)
                + ["advance difference"],
            rows: rows.map { row in
                [row.option.rawValue, "\(row.workers)", "\(row.limits.maximumPieceCells)",
                 "\(row.limits.maximumVisitedCellsPerTick)", "\(row.samples)"]
                    + SpikeTimingColumn.allCases.map { row[$0].text }
                    + [String(format: "%+.3f/%+.3f", row.advanceDifferenceP50, row.advanceDifferenceP95)]
            })
    }
}

/// Whether the machine was steady: the baseline's `advance` in each half of the rounds.
struct SpikeBaselineHalves: Encodable {
    let scene: String
    let workers: Int
    let firstHalfP95: Double
    let secondHalfP95: Double
    /// False when the halves differ by more than 20%: measure again.
    let isSteady: Bool

    static func halves(scene: String, arms: [SpikeArm], samples: [[SpikePhaseTimes]]) -> [SpikeBaselineHalves] {
        arms.indices.filter { arms[$0].option == .staysFloating }.map { index in
            let advance = samples[index].map(\.advance)
            let first = SpikePercentiles(nanoseconds: Array(advance.prefix(advance.count / 2))).p95
            let second = SpikePercentiles(nanoseconds: Array(advance.suffix(advance.count / 2))).p95
            return SpikeBaselineHalves(scene: scene, workers: arms[index].workers, firstHalfP95: first,
                                       secondHalfP95: second,
                                       isSteady: max(first, second) <= 1.2 * min(first, second))
        }
    }
}

enum SpikeTimings {
    static let workerCounts = [1, 2, 4]
    static let candidateCaps = [256, 1024, 4096]
    static let budgetMultiples = [2, 4, 8]
    /// The bound the limits are chosen by: an eighth of the 8 ms an idle cave tick may take.
    static let boundMilliseconds = 1.0
    static let discardedRounds = 2

    /// Runs `body` once per arm and round, each round starting one arm later
    /// than the one before. The first rounds are not `isMeasured`.
    static func interleave(arms: Int, rounds: Int, body: (_ arm: Int, _ isMeasured: Bool) throws -> Void) rethrows {
        for round in 0..<(discardedRounds + rounds) {
            for offset in 0..<arms { try body((round + offset) % arms, round >= discardedRounds) }
        }
    }

    static func sweepLimits(cap: Int) -> SpikeSearchLimits {
        SpikeSearchLimits(maximumPieceCells: cap, maximumVisitedCellsPerTick: 8 * cap)
    }
}

// MARK: - Quiet scene

/// An untouched cave around the spawn, simulated as the camera would.
struct SpikeQuietScene: Encodable {
    static let warmUpTicks = 120
    static let ticksPerRound = 100

    struct Activity: Encodable {
        let option: SpikeOption
        let workers: Int
        /// Over all measured ticks.
        var removedStaticCells = 0
        var detachedPieces = 0
    }

    let seed: String
    let width: Int
    let height: Int
    let rounds: Int
    let rows: [SpikeTimingRow]
    let activity: [Activity]
    let halves: [SpikeBaselineHalves]

    static func measure(width: Int = 1024, height: Int = 512, rounds: Int = 20) throws -> SpikeQuietScene {
        var arms: [SpikeArm] = []
        var sessions: [SpikeSession] = []
        for workers in SpikeTimings.workerCounts {
            let run = try CaveRun(seed: DailyWorld.seed, width: width, height: height,
                                  schedule: .phased(workers: workers))
            guard let viewport = FixtureViewport(drawableWidth: 480, drawableHeight: 270,
                                                 center: run.character.cameraCenter, longEdgeCells: 200)
            else { preconditionFailure("The quiet view is a valid viewport") }
            for option in SpikeOption.allCases {
                arms.append(SpikeArm(option: option, workers: workers, limits: .chosen))
                sessions.append(SpikeSession(simulation: run.simulation, option: option, limits: .chosen,
                                             script: SpikeScript(), activeChunks: viewport.activeChunks))
            }
        }
        for index in sessions.indices {
            for _ in 0..<warmUpTicks { _ = try sessions[index].step() }
        }
        var samples = [[SpikePhaseTimes]](repeating: [], count: arms.count)
        var activity = arms.map { Activity(option: $0.option, workers: $0.workers) }
        try SpikeTimings.interleave(arms: arms.count, rounds: rounds) { arm, isMeasured in
            for _ in 0..<ticksPerRound {
                let report = try sessions[arm].step()
                guard isMeasured else { continue }
                samples[arm].append(report.phaseNanoseconds)
                activity[arm].removedStaticCells += report.removed
                activity[arm].detachedPieces += report.search?.detached.count ?? 0
            }
        }
        return SpikeQuietScene(seed: "\(DailyWorld.seed)", width: width, height: height, rounds: rounds,
                               rows: SpikeTimingRow.rows(arms: arms, samples: samples),
                               activity: activity.filter { $0.option != .staysFloating },
                               halves: SpikeBaselineHalves.halves(scene: "quiet", arms: arms, samples: samples))
    }

    func printTables() {
        SpikeTimingRow.printTable("Quiet scene: cave \(width)x\(height), seed \(seed), \(rounds) rounds of "
                                    + "\(Self.ticksPerRound) ticks", rows)
        SpikeTable.print("Quiet scene: static cells removed in all measured ticks",
                         header: ["option", "workers", "removed static cells", "detached pieces"],
                         rows: activity.map {
                             [$0.option.rawValue, "\($0.workers)", "\($0.removedStaticCells)", "\($0.detachedPieces)"]
                         })
    }
}

// MARK: - Worst case

/// The largest blast a tick allows, under a rock slab and beside 23 thin rock
/// fingers that it cuts free.
enum SpikeWorstCaseScene {
    static let blast = ExplosionInput(center: CellPosition(x: 0, y: 0), radius: 13, power: 10_000)
    /// The step before it warms up the freshly built simulation.
    static let blastTick: UInt64 = 2
    private static let fingerLength = 8

    /// One cell wide, from just outside the disk outward.
    static let fingers: [[CellPosition]] = {
        /// The last disk cell from the centre along a row or column that lies `offset` beside it.
        func reach(_ offset: Int) -> Int {
            (0...blast.radius).last { $0 * $0 + offset * offset <= blast.radius * blast.radius } ?? 0
        }
        let lengths = 1...fingerLength
        let sideways = ([-8] + Array(stride(from: -4, through: 10, by: 2))).flatMap { y in
            [-1, 1].map { side in lengths.map { CellPosition(x: side * (reach(y) + $0), y: y) } }
        }
        let downward = stride(from: -8, through: 8, by: 4).map { x in
            lengths.map { CellPosition(x: x, y: -(reach(x) + $0)) }
        }
        return sideways + downward
    }()

    static func makeSession(option: SpikeOption, workers: Int, limits: SpikeSearchLimits) throws -> SpikeSession {
        var simulation = Simulation(seed: 7, worldRect: ChunkRegion(x: -2...1, y: -1...1),
                                    schedule: try .phased(workers: workers))
        let radius = blast.radius
        for y in -radius...radius {
            for x in -radius...radius where x * x + y * y <= radius * radius {
                simulation.set(.solid, at: CellPosition(x: x, y: y))
            }
        }
        for y in 14...73 {
            for x in -40...39 { simulation.set(.solid, at: CellPosition(x: x, y: y)) }
        }
        for cell in fingers.joined() { simulation.set(.solid, at: cell) }
        return SpikeSession(simulation: simulation, option: option, limits: limits,
                            script: SpikeScript(explosions: [blastTick: [blast]]))
    }

    /// What the blast does on its tick, taken from a simulation of its own.
    struct DirectBlast {
        let destroyed: [CellPosition]
        /// Where the debris particles start, before they move.
        let debrisStarts: [CellPosition]
        /// Destroyed cells that are static again after the tick, as debris landed there.
        let refilled: Int
    }

    static func blastDirectly() throws -> DirectBlast {
        var session = try makeSession(option: .staysFloating, workers: 1, limits: .chosen)
        _ = try session.step()
        var simulation = session.simulation
        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0
        let result = simulation.applyExplosion(input: blast, tick: simulation.currentTick + 1,
                                               explodedCells: &explodedCells, blastCellCount: &blastCellCount)
        _ = try session.step()
        return DirectBlast(destroyed: result.destroyed,
                           debrisStarts: simulation.debrisState.particles.map { $0.position.cell() },
                           refilled: result.destroyed.count {
                               SpikeSearch.isStatic(session.simulation.material(at: $0))
                           })
    }
}

struct SpikeWorstCase: Encodable {
    static let aftermathTicks = 8

    /// What one arm's search found in the blast step.
    struct BlastStep: Encodable, Equatable {
        let option: SpikeOption
        let workers: Int
        let limits: SpikeSearchLimits
        let removed: Int
        let detachedPieces: Int
        let detachedCells: Int
        let cappedSearches: Int
        let visitedCells: Int
        let leftoverSeeds: Int
        /// Over the blast step and its aftermath.
        let maximumLeftovers: Int
    }

    struct CapRow: Encodable {
        let limits: SpikeSearchLimits
        /// The option with the highest added p95.
        let option: SpikeOption
        let addedP95: Double
        let isWithinBound: Bool
    }

    let fragmentsBuilt: Int
    let rounds: Int
    let blastRows: [SpikeTimingRow]
    let aftermathRows: [SpikeTimingRow]
    /// One entry per arm that searches, or more if its samples disagreed.
    let blastSteps: [BlastStep]
    let capSweep: [CapRow]
    let halves: [SpikeBaselineHalves]

    static func measure(rounds: Int = 40) throws -> SpikeWorstCase {
        var arms = SpikeTimings.workerCounts.flatMap { workers in
            SpikeOption.allCases.map { SpikeArm(option: $0, workers: workers, limits: .chosen) }
        }
        for cap in SpikeTimings.candidateCaps {
            for option in SpikeOption.allCases where option != .staysFloating {
                let arm = SpikeArm(option: option, workers: 1, limits: SpikeTimings.sweepLimits(cap: cap))
                if !arms.contains(arm) { arms.append(arm) }
            }
        }
        var blastSamples = [[SpikePhaseTimes]](repeating: [], count: arms.count)
        var aftermathSamples = blastSamples
        var blastSteps = [[BlastStep]](repeating: [], count: arms.count)
        try SpikeTimings.interleave(arms: arms.count, rounds: rounds) { index, isMeasured in
            let arm = arms[index]
            var session = try SpikeWorstCaseScene.makeSession(option: arm.option, workers: arm.workers,
                                                              limits: arm.limits)
            _ = try session.step()
            let report = try session.step()
            let aftermath = try (0..<aftermathTicks).map { _ in try session.step().phaseNanoseconds }
            guard isMeasured else { return }
            blastSamples[index].append(report.phaseNanoseconds)
            aftermathSamples[index] += aftermath
            guard let search = report.search else { return }
            let step = BlastStep(option: arm.option, workers: arm.workers, limits: arm.limits,
                                 removed: report.removed, detachedPieces: search.detached.count,
                                 detachedCells: search.detached.reduce(0) { $0 + $1.cells.count },
                                 cappedSearches: search.cappedSearches, visitedCells: search.visitedCells,
                                 leftoverSeeds: search.leftoverSeeds.count,
                                 maximumLeftovers: session.maximumLeftovers)
            if !blastSteps[index].contains(step) { blastSteps[index].append(step) }
        }
        let blastRows = SpikeTimingRow.rows(arms: arms, samples: blastSamples)
        return SpikeWorstCase(
            fragmentsBuilt: SpikeWorstCaseScene.fingers.count, rounds: rounds, blastRows: blastRows,
            aftermathRows: SpikeTimingRow.rows(arms: arms, samples: aftermathSamples),
            blastSteps: blastSteps.flatMap { $0 },
            capSweep: SpikeTimings.candidateCaps.map { capRow(cap: $0, blastRows: blastRows) },
            halves: SpikeBaselineHalves.halves(scene: "worst case", arms: arms, samples: blastSamples))
    }

    private static func capRow(cap: Int, blastRows: [SpikeTimingRow]) -> CapRow {
        let limits = SpikeTimings.sweepLimits(cap: cap)
        let slowest = blastRows
            .filter { $0.workers == 1 && $0.limits == limits && $0.option != .staysFloating }
            .max { $0[.added].p95 < $1[.added].p95 }
        guard let slowest else { preconditionFailure("Every candidate cap is measured on one worker") }
        return CapRow(limits: limits, option: slowest.option, addedP95: slowest[.added].p95,
                      isWithinBound: slowest[.added].p95 <= SpikeTimings.boundMilliseconds)
    }

    func printTables() {
        SpikeTimingRow.printTable("Worst case: the blast step, \(rounds) rounds", blastRows)
        SpikeTimingRow.printTable("Worst case: the \(Self.aftermathTicks) steps after the blast", aftermathRows)
        SpikeTable.print("Worst case: what the blast step's search found (\(fragmentsBuilt) fragments built)",
                         header: ["option", "workers", "cap", "budget", "removed", "detached pieces",
                                  "detached cells", "capped searches", "visited cells", "leftover seeds",
                                  "maximum leftovers"],
                         rows: blastSteps.map {
                             [$0.option.rawValue] + [$0.workers, $0.limits.maximumPieceCells,
                                                     $0.limits.maximumVisitedCellsPerTick, $0.removed,
                                                     $0.detachedPieces, $0.detachedCells, $0.cappedSearches,
                                                     $0.visitedCells, $0.leftoverSeeds, $0.maximumLeftovers]
                                 .map(String.init)
                         })
        SpikeTable.print("Cap sweep: highest added p95 over all options, one worker, blast step",
                         header: ["cap", "budget", "slowest option", "added p95 ms", "within bound"],
                         rows: capSweep.map {
                             ["\($0.limits.maximumPieceCells)", "\($0.limits.maximumVisitedCellsPerTick)",
                              $0.option.rawValue, String(format: "%.3f", $0.addedP95), "\($0.isWithinBound)"]
                         })
    }
}

// MARK: - Budget sweep

/// `SpikeSearch.run` alone on nine rock slabs, each larger than any candidate cap.
struct SpikeBudgetSweep: Encodable {
    static let slabCount = 9

    struct Row: Encodable {
        let limits: SpikeSearchLimits
        let budgetMultiple: Int
        let samples: Int
        let milliseconds: SpikePercentiles
        let visitedCells: Int
        let leftoverSeeds: Int
        let isWithinBound: Bool
    }

    let rows: [Row]

    static func measure(rounds: Int = 40) -> SpikeBudgetSweep {
        let worldRect = ChunkRegion(x: -4...3, y: -2...1)
        let seeds = [-100, -30, 40].flatMap { y in [-115, -35, 45].map { CellPosition(x: $0, y: y) } }
        precondition(seeds.count == slabCount)
        var simulation = Simulation(seed: 7, worldRect: worldRect)
        for seed in seeds {
            for y in seed.y..<(seed.y + 60) {
                for x in seed.x..<(seed.x + 70) { simulation.set(.solid, at: CellPosition(x: x, y: y)) }
            }
        }
        let snapshot = simulation.snapshot
        let area = SpikeSearchArea(worldRect: worldRect, active: nil, resident: nil)
        let arms = SpikeTimings.candidateCaps.flatMap { cap in
            SpikeTimings.budgetMultiples.map { multiple in
                (multiple: multiple,
                 limits: SpikeSearchLimits(maximumPieceCells: cap, maximumVisitedCellsPerTick: multiple * cap))
            }
        }
        var samples = [[UInt64]](repeating: [], count: arms.count)
        var results = [SpikeSearchResult](repeating: SpikeSearchResult(), count: arms.count)
        SpikeTimings.interleave(arms: arms.count, rounds: rounds) { arm, isMeasured in
            let start = DispatchTime.now().uptimeNanoseconds
            let result = SpikeSearch.run(seeds: seeds, leftovers: [], snapshot: snapshot, area: area,
                                         limits: arms[arm].limits)
            let elapsed = DispatchTime.now().uptimeNanoseconds - start
            results[arm] = result
            if isMeasured { samples[arm].append(elapsed) }
        }
        return SpikeBudgetSweep(rows: arms.indices.map { index in
            let percentiles = SpikePercentiles(nanoseconds: samples[index])
            return Row(limits: arms[index].limits, budgetMultiple: arms[index].multiple,
                       samples: samples[index].count, milliseconds: percentiles,
                       visitedCells: results[index].visitedCells,
                       leftoverSeeds: results[index].leftoverSeeds.count,
                       isWithinBound: percentiles.p95 <= SpikeTimings.boundMilliseconds)
        })
    }

    func printTable() {
        SpikeTable.print("Budget sweep: the search alone on \(Self.slabCount) slabs of 4200 cells",
                         header: ["cap", "budget", "multiple", "samples", "p50/p95 ms", "visited cells",
                                  "leftover seeds", "within bound"],
                         rows: rows.map {
                             ["\($0.limits.maximumPieceCells)", "\($0.limits.maximumVisitedCellsPerTick)",
                              "\($0.budgetMultiple)x", "\($0.samples)", $0.milliseconds.text, "\($0.visitedCells)",
                              "\($0.leftoverSeeds)", "\($0.isWithinBound)"]
                         })
    }
}

// MARK: - All measurements

/// The limits the measurements lead to.
struct SpikeLimitRecommendation: Encodable {
    let limits: SpikeSearchLimits
    /// False: no candidate cap stayed within the bound, and the smallest was taken.
    let isCapWithinBound: Bool
    let isBudgetWithinBound: Bool
    let equalsChosen: Bool

    init(capSweep: [SpikeWorstCase.CapRow], budgetSweep: SpikeBudgetSweep) {
        let passingCap = capSweep.filter(\.isWithinBound).map(\.limits.maximumPieceCells).max()
        guard let cap = passingCap ?? SpikeTimings.candidateCaps.min() else {
            preconditionFailure("There are candidate caps")
        }
        let passingBudget = budgetSweep.rows
            .filter { $0.limits.maximumPieceCells == cap && $0.isWithinBound }
            .map(\.limits.maximumVisitedCellsPerTick).max()
        limits = SpikeSearchLimits(maximumPieceCells: cap, maximumVisitedCellsPerTick: passingBudget ?? 2 * cap)
        isCapWithinBound = passingCap != nil
        isBudgetWithinBound = passingBudget != nil
        equalsChosen = limits == .chosen
    }
}

struct SpikeMachine: Encodable {
    let model: String
    let processor: String
    let cores: Int
    let system: String
    let configuration: String

    static func current() throws -> SpikeMachine {
        #if DEBUG
        let configuration = "debug"
        #else
        let configuration = "release"
        #endif
        return SpikeMachine(model: try systemValue("hw.model"), processor: try systemValue("machdep.cpu.brand_string"),
                            cores: ProcessInfo.processInfo.processorCount,
                            system: ProcessInfo.processInfo.operatingSystemVersionString,
                            configuration: configuration)
    }

    /// Over the last 1, 5 and 15 minutes.
    static func loadAverage() throws -> [Double] {
        var averages = [Double](repeating: 0, count: 3)
        guard getloadavg(&averages, 3) == 3 else { throw POSIXError(.EIO) }
        return averages
    }

    private static func systemValue(_ name: String) throws -> String {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0 else { throw POSIXError(.ENOENT) }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { throw POSIXError(.ENOENT) }
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
}

/// Everything `measurements.json` holds. Times are milliseconds.
struct SpikeMeasurements: Encodable {
    let machine: SpikeMachine
    let loadAverageBefore: [Double]
    let loadAverageAfter: [Double]
    let discardedRounds: Int
    let boundMilliseconds: Double
    let chosen: SpikeSearchLimits
    let recommendation: SpikeLimitRecommendation
    let quiet: SpikeQuietScene
    let worstCase: SpikeWorstCase
    let budgetSweep: SpikeBudgetSweep

    static func measure() throws -> SpikeMeasurements {
        let machine = try SpikeMachine.current()
        let loadAverageBefore = try SpikeMachine.loadAverage()
        let quiet = try SpikeQuietScene.measure()
        SpikeTable.progress("quiet scene measured")
        let worstCase = try SpikeWorstCase.measure()
        SpikeTable.progress("worst case measured")
        let budgetSweep = SpikeBudgetSweep.measure()
        return SpikeMeasurements(
            machine: machine, loadAverageBefore: loadAverageBefore, loadAverageAfter: try SpikeMachine.loadAverage(),
            discardedRounds: SpikeTimings.discardedRounds, boundMilliseconds: SpikeTimings.boundMilliseconds,
            chosen: .chosen,
            recommendation: SpikeLimitRecommendation(capSweep: worstCase.capSweep, budgetSweep: budgetSweep),
            quiet: quiet, worstCase: worstCase, budgetSweep: budgetSweep)
    }

    func printTables() {
        func text(_ averages: [Double]) -> String {
            averages.map { String(format: "%.2f", $0) }.joined(separator: " ")
        }
        print("""

            Machine: \(machine.model), \(machine.processor), \(machine.cores) cores, \(machine.system), \
            \(machine.configuration) build
            Load average before: \(text(loadAverageBefore)); after: \(text(loadAverageAfter))
            Rounds: quiet \(quiet.rounds), worst case \(worstCase.rounds), after \(discardedRounds) discarded rounds each
            """)
        quiet.printTables()
        worstCase.printTables()
        budgetSweep.printTable()
        SpikeTable.print("Baseline: p95 of advance in each half of the rounds",
                         header: ["scene", "workers", "first half ms", "second half ms", "verdict"],
                         rows: (quiet.halves + worstCase.halves).map {
                             [$0.scene, "\($0.workers)", String(format: "%.3f", $0.firstHalfP95),
                              String(format: "%.3f", $0.secondHalfP95),
                              $0.isSteady ? "steady" : "differs by over 20%: measure again"]
                         })
        print("""

            Recommended limits: cap \(recommendation.limits.maximumPieceCells) \
            (\(recommendation.isCapWithinBound ? "within" : "no candidate within") the bound of \(boundMilliseconds) ms), \
            budget \(recommendation.limits.maximumVisitedCellsPerTick) \
            (\(recommendation.isBudgetWithinBound ? "within" : "no candidate within") the bound)
            SpikeSearchLimits.chosen: cap \(chosen.maximumPieceCells), budget \(chosen.maximumVisitedCellsPerTick) \
            (\(recommendation.equalsChosen ? "equal to" : "DIFFERENT FROM") the recommendation)
            """)
    }
}

// MARK: - Floating pieces in generated worlds

/// Terrain that floats in a generated world before anything is dug.
struct SpikeFloatingCount: Encodable {
    static let buckets = [1...7, 8...47, 48...255, 256...1023, 1024...4096]

    struct Tally: Encodable {
        /// Pieces of at most this many cells; `nil` counts all of them.
        let maximumPieceCells: Int?
        let pieces: Int
        let cells: Int
    }

    struct Bucket: Encodable {
        let cells: String
        let pieces: Int
        let totalCells: Int
    }

    let seed: String
    let world: String
    let width: Int
    let height: Int
    let tallies: [Tally]
    let bySize: [Bucket]
    /// Pieces only of ice and permafrost, which fall by themselves. Included in all counts above.
    let settlingOnlyPieces: Int
    let generationSeconds: Double

    /// The base level of a run. Also returns the cells, to check the count against `SpikeSearch`.
    static func cave(seed: UInt64, width: Int = 1024, height: Int = 512)
        -> (count: SpikeFloatingCount, world: CaveWorld) {
        var generated: CaveWorld?
        let duration = ContinuousClock().measure {
            generated = CaveWorldGenerator(seed: seed, width: width, height: height).generate()
        }
        guard let world = generated else { preconditionFailure("The clock runs the generator") }
        let extents = world.extents
        var materials = [Material](repeating: .empty, count: extents.width * extents.height)
        for (position, material) in world.cells {
            materials[(position.y - extents.minY) * extents.width + position.x - extents.minX] = material
        }
        return (SpikeFloatingCount(seed: seed, world: "cave", width: extents.width, height: extents.height,
                                   materials: materials, generation: duration), world)
    }

    /// A square right below the surface, centred on the column the player starts in.
    static func streamed(seed: UInt64, size: Int = 2048) -> SpikeFloatingCount {
        let generator = StreamedWorldGenerator(seed: seed)
        let bounds = StreamedWorld.worldCells
        let spawnColumn = generator.corridorCenterX(atY: StreamedRun.spawnCenterRowY)
        let minX = min(max(spawnColumn - size / 2, bounds.minX), bounds.maxX + 1 - size)
        let rect = SimulationCore.CellRect(minX: minX, minY: bounds.maxY + 1 - size,
                                           maxX: minX + size - 1, maxY: bounds.maxY)
        var materials: [Material] = []
        let duration = ContinuousClock().measure { materials = generator.materials(in: rect) }
        return SpikeFloatingCount(seed: seed, world: "streamed", width: size, height: size,
                                  materials: materials, generation: duration)
    }

    private init(seed: UInt64, world: String, width: Int, height: Int, materials: [Material],
                 generation: Duration) {
        let pieces = Self.floatingPieces(materials: materials, width: width, height: height)
        self.seed = "\(seed)"
        self.world = world
        self.width = width
        self.height = height
        tallies = (SpikeTimings.candidateCaps.map(Optional.some) + [nil]).map { cap in
            let counted = pieces.filter { $0.cells <= cap ?? .max }
            return Tally(maximumPieceCells: cap, pieces: counted.count, cells: counted.reduce(0) { $0 + $1.cells })
        }
        bySize = Self.buckets.map { bucket in
            let counted = pieces.filter { bucket.contains($0.cells) }
            return Bucket(cells: "\(bucket.lowerBound)-\(bucket.upperBound)", pieces: counted.count,
                          totalCells: counted.reduce(0) { $0 + $1.cells })
        }
        settlingOnlyPieces = pieces.count(where: \.isSettlingOnly)
        generationSeconds = generation / .seconds(1)
    }

    /// Every connected static piece that touches neither the edge nor an
    /// indestructible cell: the rule of `SpikeSearch`, without a cap.
    private static func floatingPieces(materials: [Material], width: Int, height: Int)
        -> [(cells: Int, isSettlingOnly: Bool)] {
        precondition(materials.count == width * height)
        let isStatic = (0...Int(UInt8.max)).map { raw in
            Material(rawValue: UInt8(raw)).map(SpikeSearch.isStatic) ?? false
        }
        var isUnvisited = materials.map { isStatic[Int($0.rawValue)] && !$0.isIndestructible }
        var pieces: [(cells: Int, isSettlingOnly: Bool)] = []
        var pending: [Int] = []
        for start in isUnvisited.indices where isUnvisited[start] {
            isUnvisited[start] = false
            pending.append(start)
            var cells = 0
            var isAttached = false
            var isSettlingOnly = true
            while let index = pending.popLast() {
                cells += 1
                isSettlingOnly = isSettlingOnly && SpikeSearch.isSettling(materials[index])
                let (y, x) = index.quotientAndRemainder(dividingBy: width)
                for (dx, dy) in [(0, -1), (-1, 0), (1, 0), (0, 1)] {
                    guard (0..<width).contains(x + dx), (0..<height).contains(y + dy) else {
                        isAttached = true
                        continue
                    }
                    let neighbor = index + dy * width + dx
                    if isUnvisited[neighbor] {
                        isUnvisited[neighbor] = false
                        pending.append(neighbor)
                    } else if materials[neighbor].isIndestructible {
                        isAttached = true
                    }
                }
            }
            if !isAttached { pieces.append((cells, isSettlingOnly)) }
        }
        return pieces
    }

    /// What `SpikeSearch` finds from every static cell of `world` with the largest candidate cap.
    static func searchedTally(of world: CaveWorld) -> (pieces: Int, cells: Int) {
        let low = SimulationGrid.locate(CellPosition(x: world.extents.minX, y: world.extents.minY)).0
        let high = SimulationGrid.locate(CellPosition(x: world.extents.maxX, y: world.extents.maxY)).0
        let worldRect = ChunkRegion(x: low.x...high.x, y: low.y...high.y)
        precondition(worldRect.width * SimulationGrid.chunkSize == world.extents.width
                        && worldRect.height * SimulationGrid.chunkSize == world.extents.height,
                     "The search takes whole chunks, so the world must fill them")
        var simulation = Simulation(seed: world.seed, worldRect: worldRect)
        for (position, material) in world.cells { simulation.set(material, at: position) }
        guard let cap = SpikeTimings.candidateCaps.max() else { preconditionFailure("There are candidate caps") }
        let seeds = world.cells.filter { SpikeSearch.isStatic($0.value) }.keys
            .sorted { ($0.y, $0.x) < ($1.y, $1.x) }
        let result = SpikeSearch.run(
            seeds: seeds, leftovers: [], snapshot: simulation.snapshot,
            area: SpikeSearchArea(worldRect: worldRect, active: nil, resident: nil),
            limits: SpikeSearchLimits(maximumPieceCells: cap, maximumVisitedCellsPerTick: .max))
        return (result.detached.count, result.detached.reduce(0) { $0 + $1.cells.count })
    }

    static func printTable(_ counts: [SpikeFloatingCount]) {
        SpikeTable.print(
            "Floating pieces in untouched worlds (pieces/cells)",
            header: ["seed", "world", "size"]
                + SpikeTimings.candidateCaps.map { "cap \($0)" } + ["no cap"] + buckets.map {
                    "\($0.lowerBound)-\($0.upperBound) cells"
                } + ["ice only", "generation s"],
            rows: counts.map { count in
                [count.seed, count.world, "\(count.width)x\(count.height)"]
                    + count.tallies.map { "\($0.pieces)/\($0.cells)" }
                    + count.bySize.map { "\($0.pieces)/\($0.totalCells)" }
                    + ["\(count.settlingOnlyPieces)", String(format: "%.2f", count.generationSeconds)]
            })
    }
}

// MARK: - Output

enum SpikeTable {
    static func print(_ title: String, header: [String], rows: [[String]]) {
        let widths = header.indices.map { column in ([header] + rows).map { $0[column].count }.max() ?? 0 }
        Swift.print("\n\(title)")
        for row in [header] + rows {
            Swift.print(zip(row, widths).map { $0.padding(toLength: $1, withPad: " ", startingAt: 0) }
                .joined(separator: "  "))
        }
    }

    /// A line that shows at once even when the output is a file.
    static func progress(_ line: String) {
        Swift.print(line)
        fflush(nil)
    }

    static func writeJSON(_ value: some Encodable, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(value).write(to: url)
    }
}
