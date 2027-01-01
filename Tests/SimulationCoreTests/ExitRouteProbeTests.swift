/// Tests for `ExitRouteProbe`: the world it searches is the one a played run reaches, and each
/// movement it relies on closes the route when taken away. Routes of authored fixtures are replayed
/// in a live `CaveRun`; routes in generated worlds hold only in the static world.
@testable import SimulationCore
import WorldTestSupport
import XCTest

final class ExitRouteProbeTests: XCTestCase {

    // MARK: - Played worlds

    /// At 1024x512, the smallest size whose level 8 has the boss arena.
    func testPlayedWorldsMatchRealTransitions() throws {
        try skipUnlessSlowTier()
        let base = DailyWorld.seed
        let width = 1024
        let height = 512
        func assertMatches(_ run: CaveRun, level: Int, file: StaticString = #filePath, line: UInt = #line) {
            let seeds = ExitRouteWorld.playedSeeds(base: base, level: level)
            XCTAssertEqual(run.level, level, file: file, line: line)
            XCTAssertEqual(run.seed, seeds.run, "Run seed at level \(level)", file: file, line: line)
            XCTAssertEqual(run.world.seed, seeds.generation, "Generation seed at level \(level)",
                           file: file, line: line)
            XCTAssertTrue(run.world == ExitRouteWorld.playedWorld(base: base, level: level,
                                                                  width: width, height: height),
                          "Probed world differs from the played one at level \(level)", file: file, line: line)
        }

        // Sanctuaries change no world, so the levels follow each other directly.
        var run = try CaveRun(seed: base, width: width, height: height, modifiers: [.noSanctuary])
        assertMatches(run, level: 1)
        for level in 2...CaveRun.bossLevel {
            XCTAssertTrue(run.requestLevelComplete())
            run = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
            assertMatches(run, level: level)
        }
        XCTAssertNotNil(run.world.arena, "Level \(run.level) has the boss arena")

        var first = try CaveRun(seed: base, width: width, height: height)
        XCTAssertTrue(first.requestLevelComplete())
        var sanctuary = try XCTUnwrap(first.nextLevel(unlockedSpellIds: []))
        assertMatches(try XCTUnwrap(sanctuary.exitSanctuary()), level: 2)
    }

    func testSnapshotHoldsTheWorldCells() throws {
        let world = ExitRouteWorld.playedWorld(base: DailyWorld.seed, level: 1, width: 128, height: 64)
        let probed = ExitRouteWorld(world: world)
        XCTAssertEqual(probed.width, 128)
        XCTAssertEqual(probed.height, 64)
        XCTAssertEqual(probed.bandRow, 4)
        var differing = 0
        for y in 0..<probed.height {
            for x in 0..<probed.width {
                let source = world.material(at: CellPosition(x: x + world.extents.minX, y: y + world.extents.minY))
                if try probed.snapshot.material(at: CellPosition(x: x, y: y)) != source { differing += 1 }
            }
        }
        XCTAssertEqual(differing, 0)
    }

    func testTwoProbesOfOneWorldGiveEqualReports() throws {
        let world = floorWorld(ledgeGrid(rise: 40, headroom: 46))
        let first = try ExitRouteProbe().probe(world)
        XCTAssertEqual(first, try ExitRouteProbe().probe(world))
        guard case .route = first.verdict else { return XCTFail("Expected a route") }
    }

    // MARK: - No route

    func testSealedBandHasNoRoute() throws {
        var grid = solid(width: 32, height: 64)
        carve(&grid, x: 2..<30, y: Self.floorRow..<(Self.floorRow + FixtureCharacter.height + 3))
        // A room in the band that holds the body, two rows of rock below the start floor.
        carve(&grid, x: 2..<30, y: 1..<(Self.floorRow - 2))
        let report = try ExitRouteProbe().probe(floorWorld(grid))
        XCTAssertEqual(report.verdict, .noRoute(.floodClosed))
        XCTAssertFalse(report.floodReachesBand)

        carve(&grid, x: 20..<(21 + FixtureCharacter.width), y: (Self.floorRow - 2)..<Self.floorRow)
        guard case .route = try ExitRouteProbe().probe(floorWorld(grid)).verdict else {
            return XCTFail("Opening the floor between the rooms gives a route")
        }
    }

    /// A shaft one cell narrower than the body can only be passed by digging it wider.
    func testDigOnlyPassageHasNoRoute() throws {
        func world(shaftWidth: Int) -> ExitRouteWorld {
            var grid = solid(width: 32, height: 64)
            let ceiling = Self.floorRow + FixtureCharacter.height + 3
            carve(&grid, x: 2..<20, y: Self.floorRow..<ceiling)
            carve(&grid, x: 20..<(20 + shaftWidth), y: 1..<ceiling)
            return floorWorld(grid)
        }
        XCTAssertEqual(try ExitRouteProbe().probe(world(shaftWidth: FixtureCharacter.width - 1)).verdict,
                       .noRoute(.floodClosed))
        try assertRouteCompletesLiveRun(world(shaftWidth: FixtureCharacter.width), grid: nil)
    }

    /// The only way down starts in mid-air with no levitation energy and nothing to recharge on.
    func testUnbrakeableDamagingFallHasNoRoute() throws {
        var grid = solid(width: 48, height: 96)
        carve(&grid, x: 2..<(3 + FixtureCharacter.width), y: 40..<92)
        carve(&grid, x: (3 + FixtureCharacter.width)..<30, y: 40..<(41 + FixtureCharacter.height))
        carve(&grid, x: 30..<(31 + FixtureCharacter.width), y: 1..<(41 + FixtureCharacter.height))
        let spawn = CellPosition(x: 2, y: 75)
        let report = try ExitRouteProbe().probe(ExitRouteWorld(grid: grid, spawn: spawn, bandRow: 6, startEnergy: 0))
        XCTAssertEqual(report.verdict, .noRoute(.searchExhausted))
        XCTAssertTrue(report.floodReachesBand)

        let braked = ExitRouteWorld(grid: grid, spawn: spawn, bandRow: 6)
        guard case .route = try ExitRouteProbe().probe(braked).verdict else {
            return XCTFail("With energy the fall can be braked")
        }
    }

    func testOnlyLavaWayHasNoRoute() throws {
        func world(_ filling: Material) -> ExitRouteWorld {
            var grid = solid(width: 32, height: 64)
            let ceiling = Self.floorRow + FixtureCharacter.height + 3
            let shaft = 20..<(21 + FixtureCharacter.width)
            carve(&grid, x: 2..<20, y: Self.floorRow..<ceiling)
            carve(&grid, x: shaft, y: 1..<ceiling)
            carve(&grid, x: shaft, y: 10..<12, filling)
            return floorWorld(grid)
        }
        let report = try ExitRouteProbe().probe(world(.lava))
        XCTAssertEqual(report.verdict, .noRoute(.searchExhausted))
        XCTAssertTrue(report.floodReachesBand)
        XCTAssertFalse(report.hazardFreeFloodReachesBand)

        guard case .route = try ExitRouteProbe().probe(world(.water)).verdict else {
            return XCTFail("Water is not a hazard")
        }
    }

    func testLandingFromTooHighInsideTheBandIsRejected() throws {
        var grid = solid(width: 32, height: 96)
        carve(&grid, x: 2..<20, y: 6..<80)
        let spawn = CellPosition(x: 8, y: 50)
        let falling = ExitRouteWorld(grid: grid, spawn: spawn, bandRow: 6, startEnergy: 0)
        XCTAssertEqual(try ExitRouteProbe().probe(falling).verdict, .noRoute(.searchExhausted))
        guard case .route = try ExitRouteProbe().probe(ExitRouteWorld(grid: grid, spawn: spawn, bandRow: 6)).verdict else {
            return XCTFail("With energy the fall into the band can be braked")
        }

        func landed(after distance: Int) -> FixtureCharacter {
            FixtureCharacter(position: CellPosition(x: 8, y: 6), grounded: true, verticalVelocity: 0,
                             verticalRemainder: 0, landedThisTick: true, lastLandingFallDistance: distance)
        }
        XCTAssertEqual(falling.judge(landed(after: PlayerVitals.safeFallCells)), .reachedBand)
        XCTAssertEqual(falling.judge(landed(after: PlayerVitals.safeFallCells + 1)), .discarded)
    }

    // MARK: - Movements

    /// With jump taken away only the step-up can climb: 3 cells, not 4.
    func testThreeCellStepIsClimbed() throws {
        let walking = ExitRouteProbe(jumps: false)
        let step = ledgeGrid(rise: 3, headroom: 3)
        try assertRouteCompletesLiveRun(floorWorld(step), grid: step, probe: walking)

        let tooHigh = try walking.probe(floorWorld(ledgeGrid(rise: 4, headroom: 4)))
        XCTAssertEqual(tooHigh.verdict, .noRoute(.searchExhausted))
        XCTAssertTrue(tooHigh.floodReachesBand)
    }

    func testJumpLedgeNeedsJump() throws {
        let grid = ledgeGrid(rise: 10, headroom: 16)
        try assertRouteCompletesLiveRun(floorWorld(grid), grid: grid)

        let report = try ExitRouteProbe(jumps: false).probe(floorWorld(grid))
        XCTAssertEqual(report.verdict, .noRoute(.searchExhausted))
        XCTAssertTrue(report.floodReachesBand)
    }

    func testHighLedgeNeedsLevitation() throws {
        let grid = ledgeGrid(rise: 40, headroom: 46)
        try assertRouteCompletesLiveRun(floorWorld(grid), grid: grid)

        let report = try ExitRouteProbe(levitates: false).probe(floorWorld(grid))
        XCTAssertEqual(report.verdict, .noRoute(.searchExhausted))
        XCTAssertTrue(report.floodReachesBand)
    }

    // MARK: - Authored worlds

    private static let floorRow = 20
    private static let spawn = CellPosition(x: 4, y: floorRow)

    private func solid(width: Int, height: Int) -> [[Material]] {
        Array(repeating: Array(repeating: Material.solid, count: width), count: height)
    }

    private func carve(_ grid: inout [[Material]], x: Range<Int>, y: Range<Int>, _ material: Material = .empty) {
        for row in y {
            for column in x { grid[row][column] = material }
        }
    }

    /// A world whose body starts standing on row `floorRow`; the band is height / 16.
    private func floorWorld(_ grid: [[Material]]) -> ExitRouteWorld {
        ExitRouteWorld(grid: grid, spawn: Self.spawn, bandRow: grid.count / CaveRun.completionBandFraction)
    }

    /// A start room, a ledge `rise` cells above its floor, and beyond the ledge a shaft to the
    /// band. The ceiling is `headroom` cells above a body standing at the start.
    private func ledgeGrid(rise: Int, headroom: Int) -> [[Material]] {
        var grid = solid(width: 48, height: 96)
        let ceiling = Self.floorRow + FixtureCharacter.height + headroom
        carve(&grid, x: 2..<20, y: Self.floorRow..<ceiling)
        carve(&grid, x: 20..<30, y: (Self.floorRow + rise)..<ceiling)
        carve(&grid, x: 30..<(31 + FixtureCharacter.width), y: 1..<ceiling)
        return grid
    }

    /// The probe finds a route. With `grid` given, its inputs also complete the level in a real
    /// run of those cells at full health; without it they are only replayed.
    private func assertRouteCompletesLiveRun(_ world: ExitRouteWorld, grid: [[Material]]?,
                                             probe: ExitRouteProbe = ExitRouteProbe(),
                                             file: StaticString = #filePath, line: UInt = #line) throws {
        guard case .route(let inputs) = try probe.probe(world).verdict else {
            return XCTFail("Expected a route", file: file, line: line)
        }
        XCTAssertTrue(try world.replayReachesBand(inputs), file: file, line: line)
        guard let grid else { return }
        var cells: [CellPosition: Material] = [:]
        for y in 0..<grid.count {
            for x in 0..<grid[y].count where grid[y][x] != .empty {
                cells[CellPosition(x: x, y: y)] = grid[y][x]
            }
        }
        var run = try CaveRun.authored(seed: 1, width: world.width, height: world.height, cells: cells,
                                       playerPosition: world.spawn)
        for input in inputs where !run.isLevelComplete {
            try run.advance(input: input)
        }
        XCTAssertTrue(run.isLevelComplete, "The witness completes the level", file: file, line: line)
        XCTAssertEqual(run.health, run.effectiveMaxHealth, "No damage on the way", file: file, line: line)
    }
}
