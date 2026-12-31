import XCTest
@testable import SimulationCore

/// Literal per-tick pins of slime, ice, powder and steam scenes. They pin
/// what a cell's turn does (moves, heat, melting, freezing, motion,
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
                    let temperature = try simulation.thermalState(at: cell).temperature
                    XCTAssertTrue((1_280..<3_680).contains(temperature) || tick < 4,
                                  "\(workers) workers, tick \(tick): \(temperature)")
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
        private var states: [(position: CellPosition, state: ThermalCellState)] = []
        private var motions: [(position: CellPosition, motion: MaterialMotionState)] = []

        /// An empty room with one-cell solid walls, floor and lid around it.
        mutating func room(x: ClosedRange<Int>, y: ClosedRange<Int>) {
            fill(.solid, x: x.lowerBound - 1...x.upperBound + 1, y: y.lowerBound - 1...y.upperBound + 1)
            fill(.empty, x: x, y: y)
        }

        mutating func fill(_ material: Material, x: ClosedRange<Int>, y: ClosedRange<Int>) {
            fills.append((material, x, y))
        }

        mutating func cell(_ material: Material, x: Int, y: Int, state: ThermalCellState? = nil,
                           motion: MaterialMotionState? = nil) {
            fill(material, x: x...x, y: y...y)
            let position = CellPosition(x: x, y: y)
            if let state { states.append((position, state)) }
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
            for entry in states {
                XCTAssertTrue(try simulation.setThermalState(entry.state, at: entry.position))
            }
            for entry in motions {
                simulation.setMotionState(entry.motion, at: entry.position)
            }
        }
    }

    /// Freed slime (a drop through y = 0, a ledge across x = 0, a blob), a
    /// slime in a corridor, ice falling through air into water and oil, ice
    /// melted by lava, ice kept between two slimes, ice freezing water across
    /// x = 64 and around the origin, and filled cups of resting slime and ice.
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
        scene.cell(.slime, x: 48, y: 21)

        for (left, liquid) in [(33, Material.water), (46, .oil)] {
            scene.room(x: left...left + 4, y: 1...18)
            scene.fill(liquid, x: left...left + 4, y: 1...4)
            scene.fill(.ice, x: left + 2...left + 3, y: 17...17)
        }

        scene.room(x: -44...(-38), y: -20...(-17))
        scene.fill(.lava, x: -44...(-43), y: -20...(-20))
        scene.fill(.ice, x: -42...(-40), y: -20...(-20))

        scene.room(x: -52...(-50), y: -20...(-20))
        scene.cell(.slime, x: -52, y: -20)
        scene.cell(.ice, x: -51, y: -20)
        scene.cell(.slime, x: -50, y: -20)

        scene.room(x: 60...67, y: -3...2)
        scene.fill(.water, x: 60...67, y: -3...0)
        scene.fill(.ice, x: 64...64, y: -3...(-2))
        // The water left of x = 64 is at 0 °C, its bottom cell 10 e short of freezing.
        for x in 60...63 {
            for y in -3...0 {
                scene.cell(.water, x: x, y: y, state: ThermalCellState(
                    temperature: -320, latentHeat: x == 63 && y == -3 ? -1_270 : 0))
            }
        }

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
        private var iceBesideSlimeMeltTick: Int?
        private var frozenAcrossBorder = false
        private var iceSankInWater = false
        private var iceSankInOil = false
        private var corridorTemperature: Int16 = 0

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
            corridorTemperature = try simulation.thermalState(at: corridor).temperature

            if lavaMeltTick == nil, simulation.material(at: CellPosition(x: -42, y: -20)) != .ice {
                lavaMeltTick = tick
            }
            if iceBesideSlimeMeltTick == nil, simulation.material(at: CellPosition(x: -51, y: -20)) != .ice {
                iceBesideSlimeMeltTick = tick
            }
            // Ice on the tub's floor cannot move, so ice left of x = 64 was water.
            if holds(.ice, x: 63...63, y: -3) { frozenAcrossBorder = true }
            if holds(.ice, x: 33...37, y: 1) { iceSankInWater = true }
            if holds(.ice, x: 46...50, y: 1) { iceSankInOil = true }
        }

        func assertCovered(workers: Int) {
            for (name, moves) in [("drop", dropMoves), ("ledge", ledgeMoves), ("corridor", corridorMoves)] {
                XCTAssertGreaterThan(moves.count, 1, "\(workers) workers: the \(name) slime never moved")
                XCTAssertTrue(zip(moves, moves.dropFirst()).allSatisfy { $1 - $0 >= 3 },
                              "\(workers) workers: the \(name) slime moved more than once in 3 turns: \(moves)")
            }
            XCTAssertTrue(slimeCrossedBorder, "\(workers) workers: no slime crossed y = 0")
            XCTAssertEqual(corridorTemperature, 0, "\(workers) workers: slime counted its turns as heat")
            XCTAssertNotNil(lavaMeltTick, "\(workers) workers: lava melted no ice")
            XCTAssertNil(iceBesideSlimeMeltTick, "\(workers) workers: slime's turns melted the ice beside it")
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
        // 50 e short of condensing.
        scene.cell(.steam, x: 63, y: -10, state: ThermalCellState(temperature: 1_280, latentHeat: -400))
        scene.room(x: 72...76, y: -10...0)
        scene.fill(.steam, x: 72...76, y: -10...(-10))
        scene.fill(.water, x: 72...76, y: -9...(-7))

        scene.room(x: 34...35, y: 0...0)
        for cell in restingSteam { scene.cell(.steam, x: cell.x, y: cell.y) }

        scene.room(x: 40...40, y: -24...(-12))
        scene.cell(.gold, x: shaftGold.x, y: shaftGold.y, state: ThermalCellState(temperature: 11),
                   motion: MaterialMotionState(velocityYQ8: -48, travelRemainderQ8: -16))
        scene.cell(.water, x: shaftWater.x, y: shaftWater.y, state: ThermalCellState(temperature: 7),
                   motion: MaterialMotionState(velocityYQ8: -32))
        return scene
    }

    private func assertBeforeSwap(_ simulation: Simulation, workers: Int) {
        XCTAssertEqual(simulation.material(at: Self.shaftGold), .gold, "\(workers) workers")
        XCTAssertEqual(simulation.material(at: Self.shaftWater), .water, "\(workers) workers")
        XCTAssertEqual(try simulation.thermalState(at: Self.shaftGold), ThermalCellState(temperature: 11),
                       "\(workers) workers")
        XCTAssertEqual(try simulation.thermalState(at: Self.shaftWater), ThermalCellState(temperature: 7),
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
        XCTAssertEqual(try simulation.thermalState(at: Self.shaftGold), ThermalCellState(temperature: 7),
                       "\(workers) workers")
        XCTAssertEqual(try simulation.thermalState(at: Self.shaftWater), ThermalCellState(temperature: 11),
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
        3887111018415111288, 9758769269082732171, 10655567493392034316,
        13905599743638016175, 11150307699420461903, 15994883182587268532,
        14464279120264130549, 14647971332772837804, 8704577899748278333,
        17568546665696769163, 3199835040130838311, 2013065837157988750,
        10851714959494492709, 2417226948255880944, 2699597766717590160,
        11272544362009356057, 4942714713430550253, 15369010047156971501,
        8397843593717520687, 4343537037997975731, 14985047619992639277,
        3124526433829809442, 16214250778686139942, 9505408820089383895,
        866634036888964650, 5884489291742407431, 16421597263307976831,
        16278472536612645068, 12383173397394138532, 3738707644529427667,
        644606339080736882, 12425351634941727478, 13291931292707172356,
        14732044941825991046, 7651336654939696486, 847463968310122520,
        16646497281676735395, 11017622014227881003, 2594097754732162313,
        12516905365526139629, 8229934542437343951, 2432062088518478057,
        5761503434493636441, 3130371556805480359, 18268440781794764709,
        7773062319509459305, 8557917832842058484, 4396044093471352304,
        13408094504289484550, 5693158279251341260, 1232378016014449526,
        11420700443737529848, 16319968101223150604, 6825064480783450439,
        2779343774816007799, 7300313733249539637, 1400144808988972679,
        17294876989803170814, 13295656522847132294, 18393671180333989215,
        3679231963278413375, 12889988110318236274, 10130454418527674316,
        14893020234590428328, 1714260431204534479, 16338653430964071690,
        17248700853675561141, 14964838485896569753, 7698367978030014552,
        5082482232709774784, 5071845504207062183, 3171289708940154112,
    ]
    private static let slimeAndIceWakeHashes: [UInt64] = [
        17796390996829627784, 12795239102187262641, 4705437703737529921,
        17796390996829627784, 17796390996829627784, 4705437703737529921,
        4705437703737529921, 17796390996829627784, 17796390996829627784,
        12795239102187262641, 4705437703737529921, 17796390996829627784,
        17796390996829627784, 12795239102187262641, 4705437703737529921,
        17796390996829627784, 17796390996829627784, 12795239102187262641,
        4705437703737529921, 17796390996829627784, 17796390996829627784,
        12795239102187262641, 4705437703737529921, 17796390996829627784,
        17796390996829627784, 12795239102187262641, 4705437703737529921,
        17796390996829627784, 17796390996829627784, 12795239102187262641,
        4705437703737529921, 17796390996829627784, 17796390996829627784,
        12795239102187262641, 4705437703737529921, 17796390996829627784,
        17796390996829627784, 12795239102187262641, 4705437703737529921,
        17796390996829627784, 17796390996829627784, 12795239102187262641,
        4705437703737529921, 17796390996829627784, 17796390996829627784,
        12795239102187262641, 4705437703737529921, 17796390996829627784,
        17796390996829627784, 12795239102187262641, 4705437703737529921,
        17796390996829627784, 17796390996829627784, 12795239102187262641,
        4705437703737529921, 17796390996829627784, 17796390996829627784,
        12795239102187262641, 4705437703737529921, 17796390996829627784,
        17796390996829627784, 12795239102187262641, 4705437703737529921,
        17796390996829627784, 17796390996829627784, 12795239102187262641,
        4705437703737529921, 17796390996829627784, 17796390996829627784,
        12795239102187262641, 4705437703737529921, 17796390996829627784,
    ]
    private static let powderAndSteamDigests: [UInt64] = [
        14060318390859978794, 1255830886130215936, 4499426769197335157,
        13554498960124673116, 6904314311295775884, 5959414063097145240,
        12194507097777352666, 14400245710671749973, 2599284910118211545,
        9714118089400692035, 14493195790180148275, 7101341960071172402,
        14108225142764211278, 9773640405635306007, 838027793369339089,
        2364956588946088401, 2881711058385000118, 4720883055881273567,
        18397961044969408167, 10256471172711618277, 8598905966777604047,
        9021078270690157490, 7036912292352275418, 10402894638652116952,
        12752377207774974975, 11575159886720065387, 7818709551593414138,
        12897608895455701015, 15159182836264798291, 13594118376492778429,
        17947230885108382926, 11760294400024853854, 2770690577569683790,
        12453061001769042565, 12239265273189606331, 7169123142244694771,
        11643037741201745411, 6484461274057030715, 12369175250542726522,
        3851738380202430421, 4005494241431751116, 9579193018211839553,
        17381714891528330780, 8662587102181298297, 2260446368122119084,
        1446512611606382966, 1667213566198175857, 18108168988618253529,
        5557851686033103604, 2495498373434369571, 14940343041303621886,
        1186492707307737458, 16357835441993449271, 5202869226820880111,
        16223904150953261916, 13234033661971675315, 16391349383542719510,
        14500110073707088161, 16469490808300899640, 3816311608410783734,
        11932426592313201383, 3937357570942238502, 8684113585374237365,
        9061416688645814689, 4860406199767760956, 749795531952776407,
        10291683756705259490, 14434664963655552219, 15367588029686220657,
        4080038024130000264, 14684235928961533026, 7333318977904355967,
    ]
    private static let powderAndSteamWakeHashes: [UInt64] = [
        14989228154979603104, 14989228154979603104, 14989228154979603104,
        14989228154979603104, 14989228154979603104, 5148396028698104112,
        6682415037851917468, 9748475203224963891, 9748475203224963891,
        9748475203224963891, 9748475203224963891, 9748475203224963891,
        9748475203224963891, 18273014061119506718, 9748475203224963891,
        5778483282496328329, 8389653581939007590, 15737610931184253183,
        3529256782221035882, 8389653581939007590, 8389653581939007590,
        8389653581939007590, 3529256782221035882, 8389653581939007590,
        8389653581939007590, 8389653581939007590, 3529256782221035882,
        9951385846445829599, 9951385846445829599, 9951385846445829599,
        9951385846445829599, 9951385846445829599, 9951385846445829599,
        6365759489400955582, 17801270419667628144, 16384435165799208960,
        16384435165799208960, 16384435165799208960, 17801270419667628144,
        17801270419667628144, 17801270419667628144, 16384435165799208960,
        17801270419667628144, 16384435165799208960, 16384435165799208960,
        16384435165799208960, 17801270419667628144, 16384435165799208960,
        16384435165799208960, 10932550514933286453, 17801270419667628144,
        16384435165799208960, 16384435165799208960, 16384435165799208960,
        17801270419667628144, 16384435165799208960, 16384435165799208960,
        17801270419667628144, 17801270419667628144, 17801270419667628144,
        17801270419667628144, 17801270419667628144, 17801270419667628144,
        17801270419667628144, 17801270419667628144, 17801270419667628144,
        9951385846445829599, 9951385846445829599, 9951385846445829599,
        6365759489400955582, 9951385846445829599, 9951385846445829599,
    ]
}
