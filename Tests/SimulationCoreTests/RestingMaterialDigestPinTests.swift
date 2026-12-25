import XCTest
@testable import SimulationCore

/// Literal per-tick pins of slime, ice, powder and steam scenes, captured at
/// commit 443c809bf, whose production sources equal unmodified main. They pin
/// what a cell's turn does (moves, heat counters, melting, freezing, motion,
/// dirty chunks and wake rects), so a change to how a turn allocates must leave
/// them alone. A pin is re-recorded only when a rules or digest change moves the
/// world; a failure prints the observed values in the form of the literals.
///
/// Every scene runs on 1, 2 and 4 workers against the same pins.
final class RestingMaterialDigestPinTests: XCTestCase {
    private static let seed: UInt64 = 42
    private static let tickCount = 72
    private static let workerCounts = [1, 2, 4]
    /// The chunks whose wake rects are pinned: every chunk the scenes touch and
    /// the ones beside them.
    private static let wakeChunks = (x: -2...2, y: -2...1)

    func testSlimeAndIceKeepPinnedDigestsAndWakeRects() throws {
        for workers in Self.workerCounts {
            var events = SlimeAndIceEvents()
            let run = try pins(of: Self.slimeAndIceScene(), workers: workers) { tick, simulation in
                try events.observe(simulation, tick: tick)
            }
            assertPins(run.digests, Self.slimeAndIceDigests, "digest", workers: workers)
            assertPins(run.wakeHashes, Self.slimeAndIceWakeHashes, "wake hash", workers: workers)
            events.assertCovered(workers: workers)
        }
    }

    func testPowdersAndSteamKeepPinnedDigestsAndWakeRects() throws {
        for workers in Self.workerCounts {
            var simulation = try Self.simulation(of: Self.powderAndSteamScene(), workers: workers)
            assertBeforeSwap(simulation, workers: workers)
            let run = try pins(advancing: &simulation) { tick, simulation in
                if tick == 1 { try assertAfterSwap(simulation, workers: workers) }
                for cell in Self.restingSteam {
                    XCTAssertEqual(simulation.material(at: cell), .steam, "\(workers) workers, tick \(tick)")
                    XCTAssertEqual(try simulation.thermalState(at: cell).heat, 1000 - UInt16(tick),
                                   "\(workers) workers, tick \(tick)")
                }
            }
            assertPins(run.digests, Self.powderAndSteamDigests, "digest", workers: workers)
            assertPins(run.wakeHashes, Self.powderAndSteamWakeHashes, "wake hash", workers: workers)
            assertPilesFellAndSteamCondensed(simulation, workers: workers)
        }
    }

    // MARK: Candidate order

    /// The offsets each mover offers, in the order `resolve` tries them.
    func testCandidateOrderIsUnchanged() {
        let sandLike: [Material] = [.sand, .gold, .bone, .ash, .corpse]
        for material in sandLike + [.ice] {
            assertCandidates(of: material, direction: 1, [(0, -1), (1, -1), (-1, -1)])
            assertCandidates(of: material, direction: -1, [(0, -1), (-1, -1), (1, -1)])
        }
        assertCandidates(of: .gunpowder, direction: 1, [(0, -1), (0, -2), (1, -1), (-1, -1)])
        assertCandidates(of: .gunpowder, direction: -1, [(0, -1), (0, -2), (-1, -1), (1, -1)])
        assertCandidates(of: .slime, direction: 1, [(0, -1), (1, 0), (-1, 0)])
        assertCandidates(of: .slime, direction: -1, [(0, -1), (-1, 0), (1, 0)])
        assertCandidates(of: .steam, direction: 1, [(0, 1), (1, 1), (-1, 1), (1, 0), (-1, 0)])
        assertCandidates(of: .steam, direction: -1, [(0, 1), (-1, 1), (1, 1), (-1, 0), (1, 0)])

        // Two cells of the same powder above: sideways right after down.
        for material in sandLike {
            assertCandidates(of: material, direction: 1, cellsAbove: 2,
                             [(0, -1), (1, 0), (-1, 0), (1, -1), (-1, -1)])
            assertCandidates(of: material, direction: -1, cellsAbove: 2,
                             [(0, -1), (-1, 0), (1, 0), (-1, -1), (1, -1)])
        }
        assertCandidates(of: .gunpowder, direction: 1, cellsAbove: 2,
                         [(0, -1), (1, 0), (-1, 0), (0, -2), (1, -1), (-1, -1)])
        assertCandidates(of: .gunpowder, direction: -1, cellsAbove: 2,
                         [(0, -1), (-1, 0), (1, 0), (0, -2), (-1, -1), (1, -1)])
        // One cell above is no pressure, and ice and slime never feel any.
        assertCandidates(of: .gold, direction: 1, cellsAbove: 1, [(0, -1), (1, -1), (-1, -1)])
        assertCandidates(of: .ice, direction: 1, cellsAbove: 2, [(0, -1), (1, -1), (-1, -1)])
        assertCandidates(of: .slime, direction: 1, cellsAbove: 2, [(0, -1), (1, 0), (-1, 0)])

        // Surrounded by water: only sinking materials keep candidates, and
        // non-powders lose the diagonals, whose side cell is not empty.
        for material in [Material.sand, .gold, .bone, .corpse] {
            assertCandidates(of: material, direction: 1, around: .water, [(0, -1), (1, -1), (-1, -1)])
        }
        assertCandidates(of: .gunpowder, direction: 1, around: .water, [(0, -1), (0, -2), (1, -1), (-1, -1)])
        assertCandidates(of: .ice, direction: 1, around: .water, [(0, -1)])
        assertCandidates(of: .steam, direction: 1, around: .water, [(0, 1)])
        assertCandidates(of: .ash, direction: 1, around: .water, [])
        assertCandidates(of: .slime, direction: 1, around: .water, [])
        for material in sandLike + [.gunpowder, .slime, .ice, .steam] {
            assertCandidates(of: material, direction: 1, around: .solid, [])
        }
    }

    // MARK: Freeze order

    /// Cold ice freezes the first visitable water cell, sides before corners,
    /// and a turn that freezes nothing and does not move is a resting write.
    func testIceFreezeOrderIsUnchanged() {
        let source = CellPosition(x: -8, y: -64)
        let order = [(0, -1), (-1, 0), (1, 0), (0, 1), (-1, -1), (1, -1), (-1, 1), (1, 1)]
            .map { CellPosition(x: source.x + $0.0, y: source.y + $0.1) }
        func turn(water: ArraySlice<CellPosition>, hidden: CellPosition? = nil) -> MaterialAction {
            MaterialBehavior.forMaterial(.ice).resolve(
                source: source, current: .ice, destinations: [], direction: 1, maximumY: 10,
                canVisit: { $0 != hidden },
                material: { water.contains($0) ? .water : .solid },
                moved: .empty, secondary: [], thermal: { _ in .zero })
        }

        for first in order.indices {
            let action = turn(water: order[first...])
            XCTAssertEqual(action.writes.map(\.0), [order[first]], "water from offset \(first)")
            XCTAssertEqual(action.thermalWrites.map(\.0), [order[first], source], "water from offset \(first)")
            XCTAssertNil(action.restingThermalWrite)
        }
        XCTAssertEqual(turn(water: order[...], hidden: order[0]).writes.map(\.0), [order[1]])

        let resting = turn(water: [])
        XCTAssertTrue(resting.writes.isEmpty && resting.moved.isEmpty && resting.thermalWrites.isEmpty)
        XCTAssertEqual(resting.restingThermalWrite?.0, source)
    }

    private func assertCandidates(of mover: Material, direction: Int, cellsAbove: Int = 0,
                                  around surroundings: Material = .empty, _ expected: [(Int, Int)],
                                  line: UInt = #line) {
        let source = CellPosition(x: 5, y: -7)
        let candidates = MaterialBehavior.forMaterial(mover).destinations(
            source: source, direction: direction, canVisit: { _ in true },
            material: { position in
                position.x == source.x && (0...cellsAbove).contains(position.y - source.y) ? mover : surroundings
            })
        XCTAssertEqual(candidates, expected.map { CellPosition(x: source.x + $0.0, y: source.y + $0.1) },
                       "\(mover), direction \(direction), \(cellsAbove) above, in \(surroundings)", line: line)
    }

    // MARK: Running a scene

    private struct PinnedRun {
        /// `snapshot.digest` after every tick.
        var digests: [UInt64] = []
        /// `wakeHash` after every tick.
        var wakeHashes: [UInt64] = []
    }

    private static func simulation(of scene: Scene, workers: Int) throws -> Simulation {
        var simulation = Simulation(seed: seed, schedule: try .phased(workers: workers))
        try scene.place(into: &simulation)
        return simulation
    }

    private func pins(of scene: Scene, workers: Int,
                      inspect: (Int, Simulation) throws -> Void) throws -> PinnedRun {
        var simulation = try Self.simulation(of: scene, workers: workers)
        return try pins(advancing: &simulation, inspect: inspect)
    }

    private func pins(advancing simulation: inout Simulation,
                      inspect: (Int, Simulation) throws -> Void) throws -> PinnedRun {
        var run = PinnedRun()
        for tick in 1...Self.tickCount {
            try simulation.advance()
            run.digests.append(simulation.snapshot.digest)
            run.wakeHashes.append(Self.wakeHash(draining: &simulation))
            try inspect(tick, simulation)
        }
        return run
    }

    /// FNV-1a of the drained dirty chunks in (y, x) order, then of the wake rect
    /// of every chunk in `wakeChunks` in (y, x) order.
    private static func wakeHash(draining simulation: inout Simulation) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        func append(_ value: Int) {
            hash = fnv1aAppendWord(hash, UInt64(bitPattern: Int64(value)))
        }
        let dirty = simulation.takeDirtyChunks().sorted { ($0.y, $0.x) < ($1.y, $1.x) }
        append(dirty.count)
        for chunk in dirty {
            append(chunk.x)
            append(chunk.y)
        }
        for y in wakeChunks.y {
            for x in wakeChunks.x {
                guard let rect = simulation.currentDirtyRect(at: ChunkPosition(x: x, y: y)) else {
                    append(-1)
                    continue
                }
                append(rect.minX)
                append(rect.maxX)
                append(rect.minY)
                append(rect.maxY)
            }
        }
        return hash
    }

    private func assertPins(_ observed: [UInt64], _ expected: [UInt64], _ name: String, workers: Int,
                            line: UInt = #line) {
        guard observed != expected else { return }
        let tick = zip(observed, expected).enumerated().first { $0.element.0 != $0.element.1 }.map { $0.offset + 1 }
        let rows = stride(from: 0, to: observed.count, by: 3).map { start in
            "        " + observed[start..<min(start + 3, observed.count)].map { "\($0)," }.joined(separator: " ")
        }
        XCTFail("\(workers) workers: \(name) differs, first at tick \(tick.map(String.init) ?? "none"); observed\n"
                    + rows.joined(separator: "\n"), line: line)
    }

    // MARK: Scenes

    /// Cells placed directly, before the first tick.
    private struct Scene {
        private var fills: [(material: Material, x: ClosedRange<Int>, y: ClosedRange<Int>)] = []
        private var heats: [(position: CellPosition, heat: UInt16)] = []
        private var motions: [(position: CellPosition, motion: MaterialMotionState)] = []

        /// An empty room with one-cell solid walls, floor and lid around it.
        mutating func room(x: ClosedRange<Int>, y: ClosedRange<Int>) {
            fill(.solid, x: x.lowerBound - 1...x.upperBound + 1, y: y.lowerBound - 1...y.upperBound + 1)
            fill(.empty, x: x, y: y)
        }

        mutating func fill(_ material: Material, x: ClosedRange<Int>, y: ClosedRange<Int>) {
            fills.append((material, x, y))
        }

        mutating func cell(_ material: Material, x: Int, y: Int, heat: UInt16? = nil,
                           motion: MaterialMotionState? = nil) {
            fill(material, x: x...x, y: y...y)
            let position = CellPosition(x: x, y: y)
            if let heat { heats.append((position, heat)) }
            if let motion { motions.append((position, motion)) }
        }

        func place(into simulation: inout Simulation) throws {
            for fill in fills {
                for y in fill.y {
                    for x in fill.x {
                        simulation.set(fill.material, at: CellPosition(x: x, y: y))
                    }
                }
            }
            for entry in heats {
                XCTAssertTrue(try simulation.setThermalState(ThermalCellState(heat: entry.heat), at: entry.position))
            }
            for entry in motions {
                simulation.setMotionState(entry.motion, at: entry.position)
            }
        }
    }

    /// Freed slime (a drop through y = 0, a ledge across x = 0, a blob), a
    /// saturated slime, ice falling through air into water and oil, ice melted by
    /// lava and by a slime that warms up, ice freezing water across x = 64 and
    /// around the origin, and filled cups of resting slime and ice.
    private static func slimeAndIceScene() -> Scene {
        var scene = Scene()
        scene.room(x: -23...(-17), y: -11...10)
        scene.cell(.slime, x: -20, y: 10)

        scene.room(x: -10...8, y: 13...24)
        scene.fill(.solid, x: -2...4, y: 20...20)
        scene.cell(.slime, x: -1, y: 21)

        scene.room(x: 14...30, y: 13...24)
        scene.fill(.solid, x: 18...22, y: 20...20)
        scene.fill(.slime, x: 19...21, y: 21...22)

        scene.room(x: 40...56, y: 21...21)
        scene.cell(.slime, x: 48, y: 21, heat: .max - 1)

        for (left, liquid) in [(33, Material.water), (46, .oil)] {
            scene.room(x: left...left + 4, y: 1...18)
            scene.fill(liquid, x: left...left + 4, y: 1...4)
            scene.fill(.ice, x: left + 2...left + 3, y: 17...17)
        }

        scene.room(x: -44...(-38), y: -20...(-17))
        scene.fill(.lava, x: -44...(-43), y: -20...(-20))
        scene.fill(.ice, x: -42...(-40), y: -20...(-20))

        scene.room(x: -52...(-50), y: -20...(-20))
        scene.cell(.slime, x: -52, y: -20, heat: 30)
        scene.cell(.ice, x: -51, y: -20)
        scene.cell(.slime, x: -50, y: -20)

        scene.room(x: 60...67, y: -3...2)
        scene.fill(.water, x: 60...67, y: -3...0)
        scene.fill(.ice, x: 64...64, y: -3...(-2))

        scene.room(x: -4...4, y: -5...2)
        scene.fill(.water, x: -4...4, y: -5...(-1))
        scene.cell(.ice, x: 0, y: 0)
        scene.cell(.ice, x: 0, y: -5)

        scene.room(x: 10...12, y: -6...(-5))
        scene.fill(.slime, x: 10...12, y: -6...(-5))
        scene.room(x: 15...18, y: -6...(-5))
        scene.fill(.ice, x: 15...18, y: -6...(-5))
        return scene
    }

    /// What must have happened in `slimeAndIceScene` for its pins to mean
    /// anything.
    private struct SlimeAndIceEvents {
        private static let drop = (x: -23...(-17), y: -11...10)
        private static let ledge = (x: -10...8, y: 13...24)
        private static let corridor = (x: 40...56, y: 21...21)

        private var dropCell = CellPosition(x: -20, y: 10)
        private var ledgeCell = CellPosition(x: -1, y: 21)
        private var corridorCell = CellPosition(x: 48, y: 21)
        private var dropMoves: [Int] = []
        private var ledgeMoves: [Int] = []
        private var corridorMoves: [Int] = []
        private var slimeCrossedBorder = false
        private var lavaMeltTick: Int?
        private var slimeMeltTick: Int?
        private var frozenAcrossBorder = false
        private var iceSankInWater = false
        private var iceSankInOil = false
        private var corridorHeat: UInt16 = 0

        mutating func observe(_ simulation: Simulation, tick: Int) throws {
            func onlySlime(in room: (x: ClosedRange<Int>, y: ClosedRange<Int>)) throws -> CellPosition {
                var found: [CellPosition] = []
                for y in room.y {
                    for x in room.x where simulation.material(at: CellPosition(x: x, y: y)) == .slime {
                        found.append(CellPosition(x: x, y: y))
                    }
                }
                XCTAssertEqual(found.count, 1, "slime cells at tick \(tick)")
                return try XCTUnwrap(found.first)
            }
            func holds(_ material: Material, x: ClosedRange<Int>, y: Int) -> Bool {
                x.contains { simulation.material(at: CellPosition(x: $0, y: y)) == material }
            }

            let drop = try onlySlime(in: Self.drop)
            if drop != dropCell { dropMoves.append(tick) }
            if dropCell.y == 0 && drop.y == -1 { slimeCrossedBorder = true }
            dropCell = drop
            let ledge = try onlySlime(in: Self.ledge)
            if ledge != ledgeCell { ledgeMoves.append(tick) }
            ledgeCell = ledge
            let corridor = try onlySlime(in: Self.corridor)
            if corridor != corridorCell { corridorMoves.append(tick) }
            corridorCell = corridor
            corridorHeat = try simulation.thermalState(at: corridor).heat

            if lavaMeltTick == nil, simulation.material(at: CellPosition(x: -42, y: -20)) != .ice {
                lavaMeltTick = tick
            }
            if slimeMeltTick == nil, simulation.material(at: CellPosition(x: -51, y: -20)) == .water {
                slimeMeltTick = tick
            }
            // Ice on the tub's floor cannot move, so ice left of x = 64 was water.
            if holds(.ice, x: 63...63, y: -3) { frozenAcrossBorder = true }
            if holds(.ice, x: 33...37, y: 1) { iceSankInWater = true }
            if holds(.ice, x: 46...50, y: 1) { iceSankInOil = true }
        }

        func assertCovered(workers: Int) {
            for (name, moves) in [("drop", dropMoves), ("ledge", ledgeMoves)] {
                XCTAssertGreaterThan(moves.count, 1, "\(workers) workers: the \(name) slime never moved")
                XCTAssertTrue(zip(moves, moves.dropFirst()).allSatisfy { $1 - $0 >= 3 },
                              "\(workers) workers: the \(name) slime moved more than once in 3 turns: \(moves)")
            }
            XCTAssertTrue(slimeCrossedBorder, "\(workers) workers: no slime crossed y = 0")
            XCTAssertEqual(corridorHeat, .max, "\(workers) workers")
            XCTAssertTrue(zip(corridorMoves, corridorMoves.dropFirst()).contains { $1 - $0 == 1 },
                          "\(workers) workers: the saturated slime did not move on consecutive turns")
            XCTAssertNotNil(lavaMeltTick, "\(workers) workers: lava melted no ice")
            XCTAssertGreaterThan(slimeMeltTick ?? 0, 1, "\(workers) workers: warming slime melted no ice")
            XCTAssertTrue(frozenAcrossBorder, "\(workers) workers: no water froze across x = 64")
            XCTAssertTrue(iceSankInWater, "\(workers) workers: no ice sank through water")
            XCTAssertTrue(iceSankInOil, "\(workers) workers: no ice sank through oil")
        }
    }

    /// Each powder's bin and the liquid on its floor. The pile starts at y >= 0,
    /// three wide, over the middle of the bin.
    private static let powderBins: [(powder: Material, x: ClosedRange<Int>, liquid: Material?)] = [
        (.gunpowder, -36...(-28), nil),
        (.gold, -24...(-16), .water),
        (.bone, -14...(-6), .oil),
        (.corpse, -4...4, nil),
        (.ash, 8...16, .water),
        (.sand, 20...28, nil),
    ]
    /// The dry room steam rises through: water in it condensed there.
    private static let chimney = (x: 61...67, y: -10...8)
    /// Steam cells of the sealed pocket; every neighbour is solid or steam.
    private static let restingSteam = [CellPosition(x: 34, y: 0), CellPosition(x: 35, y: 0)]
    /// Gold directly above water in a one-wide shaft, both inside one phased
    /// tile, with air under the water.
    private static let shaftGold = CellPosition(x: 40, y: -17)
    private static let shaftWater = CellPosition(x: 40, y: -18)

    /// Six-deep piles of every powder falling through y = 0 into separate bins,
    /// some onto a liquid, steam rising through air and water, steam sealed in a
    /// pocket, and a gold and water swap in a shaft.
    private static func powderAndSteamScene() -> Scene {
        var scene = Scene()
        for bin in powderBins {
            scene.room(x: bin.x, y: -10...6)
            // Gunpowder falls two cells a turn and would pass a one-cell floor.
            scene.fill(.solid, x: bin.x, y: -12...(-12))
            if let liquid = bin.liquid { scene.fill(liquid, x: bin.x, y: -10...(-10)) }
            let center = bin.x.lowerBound + 4
            scene.fill(bin.powder, x: center - 1...center + 1, y: 0...5)
        }

        scene.room(x: chimney.x, y: chimney.y)
        scene.fill(.steam, x: 63...65, y: -10...(-9))
        scene.cell(.steam, x: 63, y: -10, heat: SteamBehavior.condensationThreshold + 5)
        scene.room(x: 72...76, y: -10...0)
        scene.fill(.steam, x: 72...76, y: -10...(-10))
        scene.fill(.water, x: 72...76, y: -9...(-7))

        scene.room(x: 34...35, y: 0...0)
        for cell in restingSteam { scene.cell(.steam, x: cell.x, y: cell.y) }

        scene.room(x: 40...40, y: -24...(-12))
        scene.cell(.gold, x: shaftGold.x, y: shaftGold.y, heat: 11,
                   motion: MaterialMotionState(velocityYQ8: -48, travelRemainderQ8: -16))
        scene.cell(.water, x: shaftWater.x, y: shaftWater.y, heat: 7,
                   motion: MaterialMotionState(velocityYQ8: -32))
        return scene
    }

    private func assertBeforeSwap(_ simulation: Simulation, workers: Int) {
        XCTAssertEqual(simulation.material(at: Self.shaftGold), .gold, "\(workers) workers")
        XCTAssertEqual(simulation.material(at: Self.shaftWater), .water, "\(workers) workers")
        XCTAssertEqual(try simulation.thermalState(at: Self.shaftGold), ThermalCellState(heat: 11),
                       "\(workers) workers")
        XCTAssertEqual(try simulation.thermalState(at: Self.shaftWater), ThermalCellState(heat: 7),
                       "\(workers) workers")
        XCTAssertEqual(try simulation.motionState(at: Self.shaftGold),
                       MaterialMotionState(velocityYQ8: -48, travelRemainderQ8: -16), "\(workers) workers")
        XCTAssertEqual(try simulation.motionState(at: Self.shaftWater),
                       MaterialMotionState(velocityYQ8: -32), "\(workers) workers")
    }

    /// The first tick: the water accelerates in place by 128, too slow for a
    /// whole cell, then the gold above it takes its cell. Heat and motion travel
    /// with each material.
    private func assertAfterSwap(_ simulation: Simulation, workers: Int) throws {
        XCTAssertEqual(simulation.material(at: Self.shaftGold), .water, "\(workers) workers")
        XCTAssertEqual(simulation.material(at: Self.shaftWater), .gold, "\(workers) workers")
        XCTAssertEqual(try simulation.thermalState(at: Self.shaftGold), ThermalCellState(heat: 7),
                       "\(workers) workers")
        XCTAssertEqual(try simulation.thermalState(at: Self.shaftWater), ThermalCellState(heat: 11),
                       "\(workers) workers")
        XCTAssertEqual(try simulation.motionState(at: Self.shaftGold),
                       MaterialMotionState(velocityYQ8: -160, travelRemainderQ8: -160), "\(workers) workers")
        XCTAssertEqual(try simulation.motionState(at: Self.shaftWater),
                       MaterialMotionState(velocityYQ8: -48, travelRemainderQ8: -16), "\(workers) workers")
    }

    /// After the last tick: every pile fell through y = 0 and spread past the
    /// three columns it started in, and the coolest steam turned to water.
    private func assertPilesFellAndSteamCondensed(_ simulation: Simulation, workers: Int) {
        func columns(of material: Material, x: ClosedRange<Int>, y: ClosedRange<Int>) -> Set<Int> {
            Set(x.filter { column in
                y.contains { simulation.material(at: CellPosition(x: column, y: $0)) == material }
            })
        }
        for bin in Self.powderBins {
            XCTAssertTrue(columns(of: bin.powder, x: bin.x, y: 0...6).isEmpty,
                          "\(workers) workers: \(bin.powder) is still above y = 0")
            XCTAssertGreaterThan(columns(of: bin.powder, x: bin.x, y: -10...(-1)).count, 3,
                                 "\(workers) workers: \(bin.powder) did not spread")
        }
        XCTAssertFalse(columns(of: .water, x: Self.chimney.x, y: Self.chimney.y).isEmpty,
                       "\(workers) workers: no steam condensed")
    }

    // MARK: Pins, one value per tick

    private static let slimeAndIceDigests: [UInt64] = [
        11135848288797723133, 14398206356250820878, 3304565571799482077,
        6481079541990021739, 14256251862180332500, 5171132161078288550,
        12497150248480549433, 1424636660964264451, 8474631889670170006,
        16176214008197493085, 13855100576554423180, 1805666535482786707,
        14740102082334424338, 18136812835162504798, 8139595126784871859,
        7170273027392096102, 4457218566690038453, 857170516208491614,
        1091371969568442192, 5539306456171498480, 3878414532544017698,
        15677412412137327897, 824197992439846184, 2508461539441549065,
        12208502220416948081, 2406997982613162548, 14660430281868104863,
        959995684071804096, 16040359268938264944, 2171113458317863168,
        5336324471827196063, 3459388184712244959, 13350026381370897056,
        7117102813434462199, 6418033814561755496, 15096370660754942788,
        16399010019875738783, 2139421946519058334, 10574903189368045767,
        17367264443376854823, 2983199341475251073, 11209416567672447334,
        364124700783180913, 17519946740044680536, 18056812311720657266,
        11940889519002577416, 5325752194026294496, 14265305859192620929,
        7397931035499266125, 581376519767606488, 11757050238274021005,
        12817737766738968188, 12464509625963221023, 11367447740943086709,
        3439018142057226324, 10978648427854435963, 21656315764072073,
        16421545785540774297, 14212429646604890017, 10284581996590849995,
        7008329663236498181, 10667252098587437899, 16807397420622804734,
        7936331893175457618, 5458221154207836470, 14549223472810803139,
        2935291757026069425, 14512540174521209408, 1694484924016507820,
        17967322280404354616, 254425535264267506, 3554823075956865053,
    ]
    private static let slimeAndIceWakeHashes: [UInt64] = [
        16999398217893495858, 13422046462699177533, 13422046462699177533,
        16999398217893495858, 13422046462699177533, 16999398217893495858,
        13422046462699177533, 16999398217893495858, 13422046462699177533,
        2444548813333490040, 16999398217893495858, 16663111620904107091,
        12771216951754561293, 12771216951754561293, 12771216951754561293,
        12771216951754561293, 12771216951754561293, 12771216951754561293,
        12771216951754561293, 12771216951754561293, 12771216951754561293,
        12771216951754561293, 12771216951754561293, 12771216951754561293,
        12771216951754561293, 12771216951754561293, 12771216951754561293,
        12771216951754561293, 12771216951754561293, 12771216951754561293,
        12771216951754561293, 12771216951754561293, 12771216951754561293,
        6230552304318700729, 6230552304318700729, 14773213926530037414,
        14773213926530037414, 14773213926530037414, 14773213926530037414,
        14773213926530037414, 14773213926530037414, 14773213926530037414,
        14773213926530037414, 14773213926530037414, 14773213926530037414,
        14773213926530037414, 14773213926530037414, 14773213926530037414,
        14773213926530037414, 14773213926530037414, 14773213926530037414,
        14773213926530037414, 14773213926530037414, 14773213926530037414,
        14773213926530037414, 14773213926530037414, 14773213926530037414,
        14773213926530037414, 14773213926530037414, 14773213926530037414,
        14773213926530037414, 14773213926530037414, 14773213926530037414,
        14773213926530037414, 14773213926530037414, 14773213926530037414,
        14773213926530037414, 14773213926530037414, 14773213926530037414,
        14773213926530037414, 14773213926530037414, 14773213926530037414,
    ]
    private static let powderAndSteamDigests: [UInt64] = [
        1572318529956175712, 5722294027994926410, 14885075679058584254,
        10000457625777556432, 13552293855279696348, 15441585962380026548,
        9595074427952971853, 7498047912387798006, 7073175847626957201,
        15245706933058809947, 9239574915096944668, 1300838092330779780,
        7608125252839771145, 194653276973864950, 9103484884831130966,
        6118363112005416882, 16463652112801988472, 6134180366119447921,
        11173768723082667876, 2218617649213459217, 6062167338798101024,
        16790090288731651703, 13633071570522260714, 11155017905108791627,
        9809450948111407241, 4957548418249207765, 8264359238979640061,
        3597516245910644232, 9200982641716392863, 189238473062640654,
        17465843430528709720, 853389996755170956, 637750803084616342,
        3616270677894010987, 2646841079023020107, 18286167492351642620,
        18348004688919881898, 1416520181767917936, 7546632938801517368,
        13749766604269929861, 13027896116049200532, 17369885160089988530,
        12524767755505203987, 14221114468914253774, 5061230247127593776,
        17225407763334020468, 3871056027703886915, 12968174251143959096,
        6894587845805286636, 1721170352179187366, 4424307076708633709,
        5198176346218992130, 9381081959250525775, 916843629807613627,
        16893134639803731852, 5686085861559955239, 15783850836038055954,
        1578389367251598275, 3721788509359664560, 290441888227789824,
        4466138055051681222, 13453732506857633713, 17681331221144935924,
        534822352611750596, 13845653552975212366, 12537363207087915095,
        9514653472994927432, 10968116547620241234, 7096369940374462283,
        15723167913376191520, 4703164798925851691, 7586192086939443754,
    ]
    private static let powderAndSteamWakeHashes: [UInt64] = [
        14989228154979603104, 14989228154979603104, 14989228154979603104,
        14989228154979603104, 14989228154979603104, 5148396028698104112,
        6682415037851917468, 9748475203224963891, 9748475203224963891,
        9748475203224963891, 9748475203224963891, 9748475203224963891,
        9748475203224963891, 9748475203224963891, 9748475203224963891,
        9748475203224963891, 3529256782221035882, 3529256782221035882,
        3529256782221035882, 3529256782221035882, 3529256782221035882,
        3529256782221035882, 9748475203224963891, 5778483282496328329,
        5778483282496328329, 5778483282496328329, 5778483282496328329,
        16384435165799208960, 16384435165799208960, 16384435165799208960,
        16384435165799208960, 16384435165799208960, 16384435165799208960,
        16384435165799208960, 16384435165799208960, 16384435165799208960,
        16384435165799208960, 16384435165799208960, 16384435165799208960,
        17801270419667628144, 17801270419667628144, 16384435165799208960,
        16384435165799208960, 16384435165799208960, 16384435165799208960,
        16384435165799208960, 16384435165799208960, 16384435165799208960,
        16384435165799208960, 16384435165799208960, 16384435165799208960,
        16384435165799208960, 16384435165799208960, 16384435165799208960,
        16384435165799208960, 16384435165799208960, 16384435165799208960,
        17801270419667628144, 17801270419667628144, 17801270419667628144,
        17801270419667628144, 17801270419667628144, 17801270419667628144,
        17801270419667628144, 17801270419667628144, 17801270419667628144,
        9951385846445829599, 9951385846445829599, 9951385846445829599,
        9951385846445829599, 9951385846445829599, 9951385846445829599,
    ]
}
