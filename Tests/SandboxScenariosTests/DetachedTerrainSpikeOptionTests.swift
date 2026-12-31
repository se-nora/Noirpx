@testable import SimulationCore
import XCTest

/// What cuts terrain free, and what each option of the detached terrain spike
/// does with it. Every session checks the whole grid after each option phase.
final class DetachedTerrainSpikeOptionTests: XCTestCase {
    /// Chunks x -2...1, y -1...1: cells x -128...127, y -64...127.
    private let worldRect = ChunkRegion(x: -2...1, y: -1...1)
    private let limits = SpikeSearchLimits(maximumPieceCells: 100, maximumVisitedCellsPerTick: 1_000)

    private func cell(_ x: Int, _ y: Int) -> CellPosition { CellPosition(x: x, y: y) }

    private func block(x: ClosedRange<Int>, y: ClosedRange<Int>) -> [CellPosition] {
        y.flatMap { row in x.map { cell($0, row) } }
    }

    private func world(_ parts: [(Material, [CellPosition])]) -> Simulation {
        var simulation = Simulation(seed: 7, worldRect: worldRect)
        for (material, positions) in parts {
            for position in positions { simulation.set(material, at: position) }
        }
        return simulation
    }

    /// A command removing `position` at `tick`: every piece below hangs from one such rock cell.
    private func cut(_ position: CellPosition, at tick: UInt64 = 1) -> SimulationCommand {
        SimulationCommand(tick: tick, position: position, material: .empty)
    }

    private func session(_ simulation: Simulation, _ option: SpikeOption, cuts: [SimulationCommand] = [],
                         explosions: [UInt64: [ExplosionInput]] = [:], active: ChunkRegion? = nil,
                         limits: SpikeSearchLimits? = nil) -> SpikeSession {
        SpikeSession(simulation: simulation, option: option, limits: limits ?? self.limits,
                     script: SpikeScript(commands: cuts, explosions: explosions),
                     activeChunks: active, checksGrid: true)
    }

    /// Steps until every piece has landed again.
    private func stepUntilLanded(_ session: inout SpikeSession, file: StaticString = #filePath,
                                 line: UInt = #line) throws {
        for _ in 0..<200 {
            _ = try session.step()
            if session.pieces.isEmpty { return }
        }
        XCTFail("The piece never landed", file: file, line: line)
    }

    private func count(_ material: Material, in session: SpikeSession) -> Int {
        SpikeGridCount(session.simulation.snapshot)[material]
    }

    private func area(active: ChunkRegion? = nil) -> SpikeSearchArea {
        SpikeSearchArea(worldRect: worldRect, active: active, resident: nil)
    }

    private func piece(_ positions: [CellPosition], id: Int = 0) -> SpikeFallingPiece {
        SpikeFallingPiece(id: id, cells: positions.map {
            SpikePieceCell(position: $0, material: .solid, thermal: .zero)
        })
    }

    /// Lands `piece` directly, checks the grid and returns the accounting.
    private func land(_ piece: SpikeFallingPiece, others: [SpikeFallingPiece] = [],
                      in simulation: inout Simulation) throws -> SpikeAccounting {
        var accounting = SpikeAccounting()
        var changes = SpikeGridChanges()
        let before = SpikeGridCount(simulation.snapshot)
        SpikeLanding.land(piece, others: others, in: &simulation, area: area(),
                          accounting: &accounting, changes: &changes)
        try changes.check(before: before, after: SpikeGridCount(simulation.snapshot),
                          staticDifference: accounting.stamped)
        return accounting
    }

    // MARK: - Causes

    /// An indestructible ceiling cell, a one-cell neck and a boulder of 25 cells.
    private let neck = CellPosition(x: 10, y: 19)
    private var boulder: [CellPosition] { block(x: 8...12, y: 14...18) }

    /// Steps until the neck is gone and checks that this very step detaches `expected`, and nothing before it does.
    private func assertDetachesWithNeck(_ simulation: Simulation, cuts: [SimulationCommand] = [],
                                        expected: [CellPosition], file: StaticString = #filePath,
                                        line: UInt = #line) throws {
        var session = session(simulation, .crumbles, cuts: cuts)
        for _ in 0..<200 {
            let report = try session.step()
            let detached = try XCTUnwrap(report.search, file: file, line: line).detached
            if SpikeSearch.isStatic(session.simulation.material(at: neck)) {
                XCTAssertEqual(detached, [], "Detached while the neck held", file: file, line: line)
                continue
            }
            XCTAssertEqual(detached.map { $0.cells.map(\.position) }, [expected], file: file, line: line)
            return
        }
        XCTFail("The neck never gave way", file: file, line: line)
    }

    func testMiningTheNeckDetachesTheBoulder() throws {
        let simulation = world([(.sanctuaryWall, [cell(10, 20)]), (.solid, [neck] + boulder)])
        try assertDetachesWithNeck(simulation, cuts: [cut(neck, at: 5)], expected: boulder)
    }

    func testAcidThroughTheNeckDetachesTheBoulder() throws {
        let rim = cell(12, 19)
        let simulation = world([(.sanctuaryWall, [cell(10, 20)]), (.wood, [neck]), (.metal, boulder + [rim]),
                                (.acid, [cell(11, 19)])])
        try assertDetachesWithNeck(simulation, expected: boulder + [rim])
    }

    func testABurntOutNeckDetachesTheBoulder() throws {
        var simulation = world([(.sanctuaryWall, [cell(10, 20)]), (.solid, boulder)])
        simulation.set(.wood, at: neck, thermal: ThermalCellState(temperature: 8_000, isBurning: true, burnElapsed: 98))
        try assertDetachesWithNeck(simulation, expected: boulder)
    }

    func testAMeltedNeckDetachesTheBoulder() throws {
        var simulation = world([(.sanctuaryWall, [cell(10, 20)]), (.permafrost, [neck]), (.solid, boulder)])
        // Hot enough to melt, too cool to boil. Heat through the rock below comes too
        // slowly: the neck gives it off through its two open sides.
        try simulation.setThermalState(ThermalCellState(temperature: 1_400), at: neck)
        try assertDetachesWithNeck(simulation, expected: boulder)
    }

    func testABlastThroughTheNeckDetachesTheBoulder() throws {
        let middle = cell(10, 21)
        let simulation = world([(.sanctuaryWall, [cell(10, 24)]), (.solid, boulder + block(x: 10...10, y: 19...23))])
        let blast = ExplosionInput(center: middle, radius: 2, power: 1_000)
        var session = session(simulation, .crumbles, explosions: [1: [blast]])

        let detached = try XCTUnwrap(session.step().search).detached

        XCTAssertFalse(SpikeSearch.isStatic(session.simulation.material(at: middle)))
        XCTAssertEqual(detached.count, 1)
        let positions = Set(try XCTUnwrap(detached.first).cells.map(\.position))
        XCTAssertTrue(positions.isSuperset(of: boulder))
        XCTAssertTrue(positions.subtracting(boulder).isSubset(of: [cell(10, 19), cell(10, 20)]),
                      "Only the neck's lower cells may still hang on the boulder")
    }

    // MARK: - Totals

    /// Rock, sandstone, permafrost and wood in one piece of 15 cells above a
    /// metal floor. The permafrost rests on the rock, so it does not settle.
    private var mixedPiece: Simulation {
        world([(.metal, block(x: -10...10, y: 0...0)),
               (.solid, block(x: 0...4, y: 10...10) + [cell(0, 11), cell(5, 10)]),
               (.permafrost, block(x: 1...3, y: 11...11)), (.sandstone, [cell(4, 11)]),
               (.wood, block(x: 0...4, y: 12...12))])
    }

    private func assertCounts(_ expected: [Material: Int], in session: SpikeSession, file: StaticString = #filePath,
                              line: UInt = #line) {
        for material in [Material.solid, .permafrost, .sandstone, .wood, .sand, .coal] {
            XCTAssertEqual(count(material, in: session), expected[material, default: 0], "\(material)",
                           file: file, line: line)
        }
    }

    func testStaysFloatingLeavesThePieceWhereItIs() throws {
        var session = session(mixedPiece, .staysFloating, cuts: [cut(cell(5, 10))])
        for _ in 0..<5 { XCTAssertNil(try session.step().search) }
        assertCounts([.solid: 6, .permafrost: 3, .sandstone: 1, .wood: 5], in: session)
        XCTAssertEqual(session.accounting, SpikeAccounting())
    }

    func testCrumblesTurnsEverythingButPermafrostToSand() throws {
        var session = session(mixedPiece, .crumbles, cuts: [cut(cell(5, 10))])
        _ = try session.step()
        assertCounts([.sand: 12, .permafrost: 3], in: session)
        XCTAssertEqual(session.accounting, SpikeAccounting(detached: 15, converted: 12, alreadyLoose: 3))
    }

    func testCrumblesWoodToCoalTurnsOnlyWoodToCoal() throws {
        var session = session(mixedPiece, .crumblesWoodToCoal, cuts: [cut(cell(5, 10))])
        _ = try session.step()
        assertCounts([.sand: 7, .coal: 5, .permafrost: 3], in: session)
        XCTAssertEqual(session.accounting, SpikeAccounting(detached: 15, converted: 12, alreadyLoose: 3))
    }

    func testFallsWholeStampsEveryMaterialBack() throws {
        var session = session(mixedPiece, .fallsWhole, cuts: [cut(cell(5, 10))])
        _ = try session.step()
        assertCounts([:], in: session)
        XCTAssertEqual(session.accounting, SpikeAccounting(detached: 15, inFlight: 15))
        try stepUntilLanded(&session)
        assertCounts([.solid: 6, .permafrost: 3, .sandstone: 1, .wood: 5], in: session)
        XCTAssertEqual(session.accounting, SpikeAccounting(detached: 15, stamped: 15))
        XCTAssertEqual(session.simulation.material(at: cell(0, 1)), .solid)
        XCTAssertEqual(session.simulation.material(at: cell(4, 2)), .sandstone)
        XCTAssertEqual(session.simulation.material(at: cell(2, 3)), .wood)
    }

    func testAGridChangeNobodyIntendedIsAnError() {
        var simulation = world([])
        let before = SpikeGridCount(simulation.snapshot)
        simulation.set(.sand, at: cell(0, 0))
        let after = SpikeGridCount(simulation.snapshot)
        XCTAssertThrowsError(try SpikeGridChanges().check(before: before, after: after, staticDifference: 0)) {
            XCTAssertEqual($0 as? SpikeError, .gridMismatch(material: .sand, expected: 0, actual: 1))
        }
    }

    func testStaysFloatingIsThePlainSimulation() throws {
        var session = session(mixedPiece, .staysFloating, cuts: [cut(cell(5, 10))])
        var plain = mixedPiece
        try plain.enqueue(cut(cell(5, 10)))
        for _ in 0..<20 {
            _ = try session.step()
            try plain.advance()
            XCTAssertEqual(session.simulation.snapshot.digest, plain.snapshot.digest)
        }
    }

    // MARK: - Heat

    /// A burning wood bar, and the rock cell it hangs from at its right end.
    private func burningBar(temperature: Int16 = 8_000) -> Simulation {
        var simulation = world([(.metal, block(x: -10...10, y: 0...0)), (.solid, [cell(3, 20)])])
        for position in block(x: 0...2, y: 20...20) {
            simulation.set(.wood, at: position, thermal: ThermalCellState(temperature: temperature, isBurning: true, burnElapsed: 5))
        }
        return simulation
    }

    func testCoalKeepsTheWoodsFireAndSandDoesNot() throws {
        let cuts = [cut(cell(3, 20))]
        var untouched = session(burningBar(), .staysFloating, cuts: cuts)
        var coal = session(burningBar(), .crumblesWoodToCoal, cuts: cuts)
        var sand = session(burningBar(), .crumbles, cuts: cuts)
        _ = try untouched.step()
        _ = try coal.step()
        _ = try sand.step()
        for position in block(x: 0...2, y: 20...20) {
            let wood = untouched.simulation.thermalUnchecked(at: position)
            XCTAssertTrue(wood.isBurning)
            XCTAssertEqual(coal.simulation.material(at: position), .coal)
            XCTAssertEqual(coal.simulation.thermalUnchecked(at: position), wood)
            XCTAssertEqual(sand.simulation.material(at: position), .sand)
            XCTAssertFalse(sand.simulation.thermalUnchecked(at: position).isBurning)
        }
    }

    func testHeatAndFireStandStillInFlight() throws {
        var session = session(burningBar(), .fallsWhole, cuts: [cut(cell(3, 20))])
        _ = try session.step()
        let lifted = try XCTUnwrap(session.pieces.first).cells.map(\.thermal)
        XCTAssertTrue(lifted.allSatisfy(\.isBurning))
        try stepUntilLanded(&session)
        XCTAssertGreaterThan(session.simulation.currentTick, 5)
        XCTAssertEqual((0...2).map { session.simulation.thermalUnchecked(at: cell($0, 1)) }, lifted)
    }

    func testThePieceStateHashSeesHeat() throws {
        var hashes: [UInt64] = []
        var offsets: [Int] = []
        for temperature: Int16 in [8_000, 8_000, 7_200] {
            var session = session(burningBar(temperature: temperature), .fallsWhole, cuts: [cut(cell(3, 20))])
            for _ in 0..<3 { _ = try session.step() }
            hashes.append(session.pieceStateHash)
            offsets.append(try XCTUnwrap(session.pieces.first).offsetY)
        }
        XCTAssertEqual(offsets, [-3, -3, -3])
        XCTAssertEqual(hashes[0], hashes[1])
        XCTAssertNotEqual(hashes[0], hashes[2])
    }

    // MARK: - Falling

    func testAPieceFallsAsFastAsSand() throws {
        let grain = cell(30, 40)
        let simulation = world([(.solid, block(x: 0...3, y: 40...41)), (.sand, [grain])])
        var session = session(simulation, .fallsWhole, cuts: [cut(cell(3, 40))])
        for expected in [0, -1, -3, -5, -7] {
            _ = try session.step()
            XCTAssertEqual(session.pieces.map(\.offsetY), [expected])
            XCTAssertEqual(session.simulation.material(at: cell(30, 40 + expected)), .sand)
        }
    }

    func testALandingPieceKeepsEveryRockCell() throws {
        let simulation = world([(.metal, block(x: -10...10, y: 0...0)), (.solid, block(x: 0...4, y: 20...23))])
        var session = session(simulation, .fallsWhole, cuts: [cut(cell(4, 23))])
        try stepUntilLanded(&session)
        XCTAssertEqual(session.accounting, SpikeAccounting(detached: 19, stamped: 19))
        XCTAssertEqual(count(.solid, in: session), 19)
        XCTAssertEqual(session.simulation.material(at: cell(0, 1)), .solid)
    }

    func testInterlockedPiecesFallTogether() throws {
        let first = block(x: 0...6, y: 10...10) + block(x: 0...0, y: 11...13) + block(x: 0...6, y: 14...14)
        let second = block(x: 2...8, y: 12...12) + block(x: 8...8, y: 13...15) + block(x: 2...8, y: 16...16)
        let simulation = world([(.metal, block(x: -10...20, y: 0...0)),
                                (.solid, first + second + [cell(-1, 14), cell(9, 16)])])
        var session = session(simulation, .fallsWhole, cuts: [cut(cell(-1, 14)), cut(cell(9, 16), at: 2)])
        _ = try session.step()
        XCTAssertEqual(session.pieces.count, 1)
        _ = try session.step()
        XCTAssertEqual(session.pieces.count, 2)
        try stepUntilLanded(&session)
        XCTAssertEqual(session.accounting, SpikeAccounting(detached: 34, stamped: 34))
        XCTAssertEqual(count(.solid, in: session), 34)
    }

    func testAPieceLandsOnTheEdgeOfTheActiveArea() throws {
        let active = ChunkRegion(x: -2...1, y: 0...1)
        let simulation = world([(.solid, block(x: 0...3, y: 10...10))])
        var session = session(simulation, .fallsWhole, cuts: [cut(cell(3, 10))], active: active)
        try stepUntilLanded(&session)
        XCTAssertEqual(session.accounting, SpikeAccounting(detached: 3, stamped: 3))
        XCTAssertEqual((0...2).map { session.simulation.material(at: cell($0, 0)) }, [.solid, .solid, .solid])
    }

    // MARK: - What is in the way

    func testWaterMovesOutOfALandingPiecesWay() throws {
        let simulation = world([(.metal, block(x: -1...7, y: 0...0) + block(x: -1...(-1), y: 1...12)
                                    + block(x: 7...7, y: 1...12)),
                                (.water, block(x: 0...6, y: 1...5)),
                                (.solid, block(x: 2...4, y: 20...21) + [cell(5, 20)])])
        var session = session(simulation, .fallsWhole, cuts: [cut(cell(5, 20))])
        try stepUntilLanded(&session)
        XCTAssertEqual(session.accounting, SpikeAccounting(detached: 6, stamped: 6, relocatedLoose: 6))
        XCTAssertEqual(count(.water, in: session), 35)
        XCTAssertEqual(session.simulation.material(at: cell(3, 1)), .solid)
    }

    func testEveryOccupantOfTheLandingSpotIsAccountedFor() throws {
        for occupant in Material.allCases {
            var simulation = world([(occupant, [cell(0, 0)])])
            let thermal = simulation.thermalUnchecked(at: cell(0, 0))
            let accounting = try land(piece([cell(0, 0)]), in: &simulation)
            switch occupant.properties.phase {
            case .empty:
                XCTAssertEqual(accounting, SpikeAccounting(stamped: 1), "\(occupant)")
            case .static:
                XCTAssertEqual(accounting, SpikeAccounting(unstampable: 1), "\(occupant)")
                XCTAssertEqual(simulation.material(at: cell(0, 0)), occupant)
            case .gas, .energy:
                XCTAssertEqual(accounting, SpikeAccounting(stamped: 1, overwrittenGas: 1), "\(occupant)")
            case .liquid, .powder:
                XCTAssertEqual(accounting, SpikeAccounting(stamped: 1, relocatedLoose: 1), "\(occupant)")
                XCTAssertEqual(simulation.material(at: cell(0, 1)), occupant)
                XCTAssertEqual(simulation.thermalUnchecked(at: cell(0, 1)), thermal, "\(occupant)")
            }
        }
    }

    func testNothingIsMovedIntoAnotherFallingPiece() throws {
        for (coveredCells, expected) in [(63, SpikeAccounting(stamped: 1, relocatedLoose: 1)),
                                         (64, SpikeAccounting(stamped: 1, lostLoose: 1))] {
            var simulation = world([(.water, [cell(0, 0)])])
            let other = piece(block(x: 0...0, y: 1...coveredCells), id: 1)
            XCTAssertEqual(try land(piece([cell(0, 0)]), others: [other], in: &simulation), expected)
            XCTAssertEqual(simulation.material(at: cell(0, 64)), expected.lostLoose == 0 ? .water : .empty)
        }
    }

    func testCellsOutsideTheWorldAreNotStamped() throws {
        var simulation = world([])
        let accounting = try land(piece([cell(0, -65), cell(0, -64)]), in: &simulation)
        XCTAssertEqual(accounting, SpikeAccounting(stamped: 1, unstampable: 1))
        XCTAssertEqual(simulation.material(at: cell(0, -64)), .solid)
    }

    // MARK: - Steps

    func testAnEmptyWorldCutsNothingFreeUnderAnyOption() throws {
        for option in SpikeOption.allCases {
            var session = session(world([]), option)
            for _ in 0..<5 {
                let report = try session.step()
                XCTAssertEqual(report.removed, 0, "\(option)")
                XCTAssertEqual(report.search, option == .staysFloating ? nil : SpikeSearchResult(), "\(option)")
            }
            XCTAssertEqual(session.accounting, SpikeAccounting(), "\(option)")
            XCTAssertEqual(session.leftoverSeeds, [], "\(option)")
            XCTAssertEqual(session.pieces, [], "\(option)")
        }
    }

    func testAPieceOfIceIsLeftToSettleByItself() throws {
        for option in [SpikeOption.crumbles, .crumblesWoodToCoal, .fallsWhole] {
            let simulation = world([(.ice, block(x: 0...2, y: 40...40)), (.solid, [cell(3, 40)])])
            var session = session(simulation, option, cuts: [cut(cell(3, 40))])
            for _ in 0..<10 { _ = try session.step() }
            XCTAssertEqual(session.accounting.detached, 0, "\(option)")
            XCTAssertGreaterThan(session.accounting.skippedSettling, 0, "\(option)")
            XCTAssertEqual(session.pieces, [], "\(option)")
            XCTAssertEqual(count(.ice, in: session), 3, "\(option)")
        }
    }

    func testAPieceOverTheTicksBudgetComesFreeOnTheNextTick() throws {
        let simulation = world([(.solid, block(x: 0...8, y: 10...10) + block(x: 20...28, y: 10...10))])
        var session = session(simulation, .crumbles, cuts: [cut(cell(8, 10)), cut(cell(28, 10))],
                              limits: SpikeSearchLimits(maximumPieceCells: 10, maximumVisitedCellsPerTick: 12))
        _ = try session.step()
        XCTAssertEqual(session.accounting.converted, 8)
        XCTAssertEqual(session.leftoverSeeds.count, 1)
        _ = try session.step()
        XCTAssertEqual(session.accounting.converted, 16)
        XCTAssertEqual(session.leftoverSeeds, [])
        XCTAssertEqual(session.maximumLeftovers, 1)
    }

    func testOnlyAStepThatWroteTakesASecondSnapshot() throws {
        let simulation = world([(.solid, block(x: 0...3, y: 40...40))])
        var session = session(simulation, .fallsWhole, cuts: [cut(cell(3, 40), at: 2)])
        let secondSnapshots = try (0..<4).map { _ in try session.step().phaseNanoseconds.secondSnapshot }
        XCTAssertEqual(secondSnapshots.map { $0 > 0 }, [false, true, false, false])
        XCTAssertEqual(session.pieces.map(\.offsetY), [-3])
    }

    // MARK: - Drawing

    func testAPieceInFlightIsDrawnAsItLookedInTheGrid() {
        for scene in [SpikeScene.ledge, .beam] {
            var simulation = scene.makeSimulation(schedule: .singleWorker)
            let inTheGrid = SpikeImage(snapshot: simulation.snapshot, pieces: [])
            for position in scene.pieceCells { simulation.set(.empty, at: position) }
            var piece = SpikeFallingPiece(id: 0, cells: scene.pieceCells.map {
                SpikePieceCell(position: $0, material: scene.pieceMaterial, thermal: .zero)
            })
            XCTAssertNotEqual(SpikeImage(snapshot: simulation.snapshot, pieces: []), inTheGrid, scene.id)
            XCTAssertEqual(SpikeImage(snapshot: simulation.snapshot, pieces: [piece]), inTheGrid, scene.id)

            piece.offsetY = -3
            let lowered = SpikeImage(snapshot: simulation.snapshot, pieces: [piece])
            let texture = scene.pieceCells.map { pixel(of: inTheGrid, at: $0) }
            let loweredTexture = scene.pieceCells.map { pixel(of: lowered, at: cell($0.x, $0.y - 3)) }
            XCTAssertEqual(loweredTexture, texture, scene.id)
        }
    }

    /// The colour a scene's picture has at a world position; its rows run from the top.
    private func pixel(of image: SpikeImage, at position: CellPosition) -> [UInt8] {
        let column = position.x - SpikeScene.viewportCenter.x + image.width / 2
        let row = image.height / 2 - 1 - position.y + SpikeScene.viewportCenter.y
        let start = (row * image.width + column) * 4
        return Array(image.pixels[start..<start + 4])
    }
}
