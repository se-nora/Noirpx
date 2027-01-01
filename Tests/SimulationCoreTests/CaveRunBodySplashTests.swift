import WorldTestSupport
import XCTest
@testable import SimulationCore

/// A closed room of indestructible wall with a flat bed of one material on its
/// floor. Cells count from the room's lower left corner.
struct BodySplashRoom {
    /// The top row of the bed.
    static let surfaceY = 39
    /// With a ledge, the columns up to this one are wall up to the surface.
    static let ledgeMaxX = 16

    var bed: Material
    /// Rows of the bed.
    var depth = 12
    var width = 64
    var height = 128
    var hasLedge = false

    func material(x: Int, y: Int) -> Material {
        if x < 4 || x >= width - 4 || y >= height - 1 { return .sanctuaryWall }
        if y > Self.surfaceY { return .empty }
        return y <= Self.surfaceY - depth || (hasLedge && x <= Self.ledgeMaxX) ? .sanctuaryWall : bed
    }
}

/// The thrown debris seen over a stretch of ticks.
struct SplashRecord {
    private(set) var ids: Set<UInt64> = []
    /// Those that were at least 4 cells above the surface.
    private(set) var highIds: Set<UInt64> = []

    mutating func observe(_ debris: DebrisState, surfaceY: Int) {
        for particle in debris.particles where particle.origin == .thrown {
            ids.insert(particle.id)
            if particle.position.cell().y >= surfaceY + 4 { highIds.insert(particle.id) }
        }
    }
}

/// The three ways into a pool: a jump from a ledge at surface level and falls
/// of so many cells down to the surface row.
enum PoolEntry: CaseIterable {
    case jump, shortDrop, longFall

    var fallCells: Int? {
        switch self {
        case .jump: return nil
        case .shortDrop: return 8
        case .longFall: return 40
        }
    }
}

/// Body splashes in the real `CaveRun`: which moves throw material, how much
/// and how high, and that it all comes back.
final class CaveRunBodySplashTests: DebrisSaveTestCase {
    private static let surfaceY = BodySplashRoom.surfaceY
    private static let startX = 30

    // MARK: - Runs

    /// A run in `room` with the character's feet `feet` rows above the surface
    /// row.
    private func makeRun(_ room: BodySplashRoom, feet: Int, x: Int = startX) throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for y in 0..<room.height {
            for x in 0..<room.width {
                cells[CellPosition(x: x, y: y)] = room.material(x: x, y: y)
            }
        }
        return try CaveRun.authored(seed: 7, width: room.width, height: room.height, cells: cells,
                                    playerPosition: CellPosition(x: x, y: Self.surfaceY + feet))
    }

    /// Advances until a step has queued a throw.
    private func advanceUntilThrow(_ run: inout CaveRun, _ label: String, horizontal: Int = 0,
                                   line: UInt = #line) throws {
        for _ in 0..<200 where run.simulation.debrisState.queuedThrows.isEmpty {
            XCTAssertEqual(run.simulation.debrisState, DebrisState(), label, line: line)
            try run.advance(horizontal: horizontal, jump: false)
        }
        XCTAssertEqual(run.simulation.debrisState.queuedThrows.count, 2, "one throw on each side, \(label)",
                       line: line)
    }

    /// The 30 ticks after the step that queued a throw.
    private func recordSplash(_ run: inout CaveRun) throws -> SplashRecord {
        var record = SplashRecord()
        for _ in 0..<30 {
            try run.advance(horizontal: 0, jump: false)
            record.observe(run.simulation.debrisState, surfaceY: Self.surfaceY)
        }
        return record
    }

    /// Cells of `material` in the grid plus particles carrying it.
    private func amount(of material: Material, in run: CaveRun) -> Int {
        run.simulation.snapshot.fullChunks.reduce(0) { $0 + $1.cells.count { $0 == material } }
            + run.simulation.debrisState.particles.count { $0.material == material }
    }

    /// Advances `ticks` ticks by `input` and checks that no step throws.
    private func assertThrowsNothing(_ run: inout CaveRun, ticks: Int, _ label: String, line: UInt = #line,
                                     input: (CaveRun) -> CharacterInput) throws {
        XCTAssertEqual(run.simulation.debrisState, DebrisState(), label, line: line)
        for tick in 1...ticks {
            try run.advance(input: input(run))
            XCTAssertEqual(run.simulation.debrisState, DebrisState(), "\(label), tick \(tick)", line: line)
        }
        XCTAssertEqual(run.outcome, .playing, label, line: line)
    }

    // MARK: - Liquids

    func testJumpShortDropAndLongFallSplashWaterAndOil() throws {
        for material in [Material.water, .oil] {
            for entry in PoolEntry.allCases {
                let label = "\(entry) into \(material)"
                let room = BodySplashRoom(bed: material, hasLedge: entry == .jump)
                var run = try makeRun(room, feet: entry.fallCells ?? 1, x: entry == .jump ? 8 : Self.startX)
                if entry == .jump {
                    for _ in 0..<3 { try run.advance(horizontal: 0, jump: false) }
                    XCTAssertTrue(run.character.grounded)
                    try run.advance(horizontal: 1, jump: true)
                }
                try advanceUntilThrow(&run, label, horizontal: entry == .jump ? 1 : 0)
                let record = try recordSplash(&run)
                XCTAssertGreaterThanOrEqual(record.highIds.count, 6, label)
                XCTAssertEqual(run.outcome, .playing, label)
            }
        }
    }

    func testLongFallThrowsMoreThanShortDropWithinCap() throws {
        let expected: [(fallCells: Int, thrown: Int)] = [(5, 8), (13, 10), (20, 12), (40, 12), (75, 12)]
        for (fallCells, thrown) in expected {
            var run = try makeRun(BodySplashRoom(bed: .water, height: 192), feet: fallCells)
            try advanceUntilThrow(&run, "fall of \(fallCells)")
            XCTAssertEqual(try recordSplash(&run).ids.count, thrown, "fall of \(fallCells)")
            XCTAssertLessThanOrEqual(thrown, maxLiveThrownDebris)
        }
    }

    /// Whatever row the body reaches on its entry tick, the pool is hit once:
    /// the hole of the first throw does not count as another entry.
    func testEntryThrowsOnceFromEveryHeight() throws {
        for material in [Material.water, .oil] {
            for fallCells in 5...30 {
                var run = try makeRun(BodySplashRoom(bed: material), feet: fallCells)
                try advanceUntilThrow(&run, "fall of \(fallCells)")
                let limit = run.simulation.debrisState.queuedThrows.reduce(0) { $0 + $1.cellLimit }
                XCTAssertEqual(try recordSplash(&run).ids.count, limit, "\(material), fall of \(fallCells)")
            }
        }
    }

    /// In pools one and two rows deep, where the body reaches the floor on or
    /// right after its entry tick, each fall still hits the pool exactly once.
    /// One row under the body is as many cells as count as immersed.
    func testShallowPoolThrowsExactlyOnceFromEveryHeight() throws {
        var wrong: [String] = []
        for material in [Material.water, .oil] {
            for depth in [1, 2] {
                for fallCells in 5...30 {
                    var run = try makeRun(BodySplashRoom(bed: material, depth: depth), feet: fallCells)
                    let expected = amount(of: material, in: run)
                    let firstId = run.simulation.debrisState.nextId
                    var splashes = 0
                    var limit = 0
                    for _ in 0..<120 {
                        try run.advance(horizontal: 0, jump: false)
                        let queued = run.simulation.debrisState.queuedThrows
                        if !queued.isEmpty {
                            splashes += 1
                            limit += queued.reduce(0) { $0 + $1.cellLimit }
                        }
                    }
                    let thrown = Int(run.simulation.debrisState.nextId - firstId)
                    if splashes != 1 || thrown == 0 || thrown > limit {
                        wrong.append("\(material) depth \(depth) fall \(fallCells): "
                                     + "\(splashes) splashes, \(thrown) thrown, limit \(limit)")
                    }
                    XCTAssertTrue(run.character.grounded, "\(material) depth \(depth) fall \(fallCells)")
                    XCTAssertEqual(amount(of: material, in: run), expected,
                                   "\(material) depth \(depth) fall \(fallCells)")
                }
            }
        }
        XCTAssertEqual(wrong, [])
    }

    /// Ten jumps on the spot out of a pool and back into it.
    func testRepeatedPoolJumpsKeepLiquidCount() throws {
        for material in [Material.water, .oil] {
            var run = try makeRun(BodySplashRoom(bed: material, depth: 6), feet: -5)
            let expected = amount(of: material, in: run)
            for _ in 0..<3 { try run.advance(horizontal: 0, jump: false) }
            for jump in 1...10 {
                XCTAssertTrue(run.character.grounded, "\(material) before jump \(jump)")
                let nextId = run.simulation.debrisState.nextId
                try run.advance(horizontal: 0, jump: true)
                for _ in 0..<300 where !run.character.grounded || !run.simulation.debrisState.particles.isEmpty
                    || !run.simulation.debrisState.queuedThrows.isEmpty {
                    try run.advance(horizontal: 0, jump: false)
                }
                XCTAssertEqual(run.simulation.debrisState.particles, [], "\(material) jump \(jump) has settled")
                XCTAssertGreaterThanOrEqual(run.simulation.debrisState.nextId, nextId + 6,
                                            "\(material) jump \(jump) splashes")
                XCTAssertEqual(amount(of: material, in: run), expected, "\(material) after jump \(jump)")
            }
        }
    }

    // MARK: - Sand

    /// The thrown sand leaves from beside the feet, and the character stands
    /// on the same cells until all of it has landed.
    func testHardSandLandingThrowsBesideFeet() throws {
        for (feet, fall) in [(28, 25), (75, 72)] {
            var run = try makeRun(BodySplashRoom(bed: .sand, height: 192), feet: feet)
            try advanceUntilThrow(&run, "fall of \(fall)")
            XCTAssertTrue(run.character.landedThisTick)
            XCTAssertEqual(run.character.lastLandingFallDistance, fall)
            let resting = CellPosition(x: Self.startX, y: Self.surfaceY + 1)
            let bodyColumns = resting.x..<resting.x + FixtureCharacter.width
            var record = SplashRecord()
            for tick in 1...200 where !(tick > 1 && run.simulation.debrisState.particles.isEmpty) {
                try run.advance(horizontal: 0, jump: false)
                if tick == 1 {
                    let columns = run.simulation.debrisState.particles.map {
                        FixedPoint(x: $0.position.x - $0.velocity.x, y: $0.position.y).cell().x
                    }
                    XCTAssertGreaterThanOrEqual(columns.count, 8)
                    XCTAssertFalse(columns.contains(where: bodyColumns.contains), "fall of \(fall)")
                }
                if tick <= 30 { record.observe(run.simulation.debrisState, surfaceY: Self.surfaceY) }
                XCTAssertEqual(run.character.position, resting, "fall of \(fall), tick \(tick)")
                for x in bodyColumns {
                    XCTAssertEqual(run.simulation.materialForGameplay(at: CellPosition(x: x, y: Self.surfaceY)), .sand,
                                   "column \(x), fall of \(fall), tick \(tick)")
                }
            }
            XCTAssertEqual(run.simulation.debrisState.particles, [], "all of it has landed")
            XCTAssertGreaterThanOrEqual(record.highIds.count, 6, "fall of \(fall)")
        }
    }

    // MARK: - No splash

    func testWalkStandBrakedAndFlatJumpThrowNothing() throws {
        /// Free fall down to 16 rows above the surface, then no faster than the
        /// safe landing speed.
        func braking(_ run: CaveRun) -> CharacterInput {
            CharacterInput(heldJump: run.character.position.y <= Self.surfaceY + 16
                           && run.character.verticalVelocity < -3)
        }
        for material in [Material.sand, .water, .oil] {
            var unbraked = try makeRun(BodySplashRoom(bed: material), feet: 40)
            try advanceUntilThrow(&unbraked, "unbraked fall on \(material)")

            var braked = try makeRun(BodySplashRoom(bed: material), feet: 40)
            try assertThrowsNothing(&braked, ticks: 90, "braked fall on \(material)", input: braking)
            XCTAssertLessThanOrEqual(braked.character.position.y, Self.surfaceY + (material == .sand ? 1 : -3),
                                     "reached the \(material)")
        }

        var onSand = try makeRun(BodySplashRoom(bed: .sand), feet: 1)
        try assertThrowsNothing(&onSand, ticks: 10, "standing on sand") { _ in CharacterInput() }
        try assertThrowsNothing(&onSand, ticks: 20, "walking on sand") { _ in CharacterInput(horizontal: 1) }
        XCTAssertGreaterThan(onSand.character.position.x, Self.startX + 4)
        try assertThrowsNothing(&onSand, ticks: 1, "jumping off sand") { _ in CharacterInput(jump: true) }
        XCTAssertFalse(onSand.character.grounded)
        try assertThrowsNothing(&onSand, ticks: 40, "landing a flat jump") { _ in CharacterInput() }
        XCTAssertTrue(onSand.character.grounded)
        XCTAssertEqual(onSand.character.lastLandingImpactVelocity, 12, "as fast as a long fall")
        XCTAssertLessThanOrEqual(onSand.character.lastLandingFallDistance, PlayerVitals.safeFallCells)

        for material in [Material.water, .oil] {
            var run = try makeRun(BodySplashRoom(bed: material, hasLedge: true), feet: 1, x: 8)
            try assertThrowsNothing(&run, ticks: 60, "walking into \(material)") { _ in CharacterInput(horizontal: 1) }
            XCTAssertGreaterThan(run.character.position.x, BodySplashRoom.ledgeMaxX)
            XCTAssertLessThan(run.character.position.y, Self.surfaceY - 4, "sank into the \(material)")
            try assertThrowsNothing(&run, ticks: 10, "standing in \(material)") { _ in CharacterInput() }
        }
    }

    func testLavaAndAcidEntryThrowNothing() throws {
        var control = try makeRun(BodySplashRoom(bed: .water), feet: 40)
        try advanceUntilThrow(&control, "water")

        for material in [Material.lava, .acid] {
            var run = try makeRun(BodySplashRoom(bed: material), feet: 40)
            run.testSetHealth(100_000)
            try assertThrowsNothing(&run, ticks: 80, "\(material)") { _ in CharacterInput() }
            XCTAssertLessThan(run.character.position.y, Self.surfaceY - 4, "sank into the \(material)")
        }
    }

    // MARK: - Conservation

    func testSplashConservesMatterUntilRest() throws {
        for material in [Material.water, .oil, .sand] {
            var run = try makeRun(BodySplashRoom(bed: material), feet: 60)
            let expected = amount(of: material, in: run)
            try advanceUntilThrow(&run, "\(material)")
            for tick in 1...300 where !(tick > 1 && run.simulation.debrisState.particles.isEmpty) {
                try run.advance(horizontal: 0, jump: false)
                XCTAssertEqual(amount(of: material, in: run), expected, "\(material), tick \(tick)")
            }
            XCTAssertEqual(run.simulation.debrisState.particles, [], "\(material) has landed")
            XCTAssertGreaterThan(run.simulation.debrisState.nextId, DebrisState().nextId + 6)
        }
    }

    // MARK: - Death and sanctuary

    /// The same landing splashes under a survivor, in a sanctuary too.
    func testFatalLandingAndDeadCharacterThrowNothing() throws {
        let visit = SanctuaryVisit(level: 1, shopInventory: SanctuaryShopInventory(offers: [], generationSeed: 7),
                                   enteredAtTick: 0, perkChoice: .empty)
        for room in [BodySplashRoom(bed: .sand), BodySplashRoom(bed: .water, depth: 1)] {
            func land(hitPoints: Int, sanctuary: SanctuaryState = .notInSanctuary) throws -> CaveRun {
                var run = try makeRun(room, feet: 40)
                run.testSetHealth(hitPoints)
                run.sanctuaryState = sanctuary
                for _ in 0..<100 where !run.character.landedThisTick {
                    XCTAssertEqual(run.simulation.debrisState, DebrisState())
                    try run.advance(horizontal: 0, jump: false)
                }
                XCTAssertTrue(run.character.landedThisTick)
                return run
            }
            let survivor = try land(hitPoints: 100)
            XCTAssertEqual(survivor.outcome, .playing)
            XCTAssertEqual(survivor.simulation.debrisState.queuedThrows.count, 2, "\(room.bed)")
            let guest = try land(hitPoints: 1, sanctuary: .inSanctuary(visit))
            XCTAssertEqual(guest.outcome, .playing)
            XCTAssertEqual(guest.simulation.debrisState, survivor.simulation.debrisState, "\(room.bed) in a sanctuary")

            var dead = try land(hitPoints: 1)
            XCTAssertEqual(dead.causeOfDeath, .fallDamage)
            for _ in 0..<30 {
                XCTAssertEqual(dead.outcome, .died)
                XCTAssertEqual(dead.simulation.debrisState, DebrisState(), "\(room.bed)")
                try dead.advance(horizontal: 1, jump: true)
            }
        }
    }

    // MARK: - Replay

    /// Saved on the tick that queued the throws, a run goes on as if it had
    /// never been saved.
    func testReplayMatchesAfterSaveBetweenQueueAndApply() throws {
        for material in [Material.water, .sand] {
            var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
            run.creatures.removeAll()
            run.biomeHazards.removeAll()
            let extents = run.world.extents
            // The room's lowest rows lie below the generated world.
            let room = BodySplashRoom(bed: material, depth: 8, height: 92)
            let origin = CellPosition(x: extents.minX + 32, y: extents.maxY - room.height + 1)
            run.mutateSimulation { simulation in
                for y in extents.minY...extents.maxY {
                    for x in 0..<room.width {
                        simulation.set(room.material(x: x, y: y - origin.y), at: CellPosition(x: origin.x + x, y: y))
                    }
                }
            }
            run.character = FixtureCharacter(position: CellPosition(x: origin.x + Self.startX,
                                                                   y: origin.y + Self.surfaceY + 30))
            try advanceUntilThrow(&run, "\(material)")

            let decoded = try caveCodec.decodeRun(try caveCodec.encodeRun(saveState(of: run)))
            var restored = try CaveRun.restore(from: decoded)
            XCTAssertEqual(restored.simulation.debrisState, run.simulation.debrisState)
            XCTAssertEqual(restored.sessionDigest, run.sessionDigest)
            var record = SplashRecord()
            for tick in 1...100 {
                try run.advance(horizontal: 0, jump: false)
                try restored.advance(horizontal: 0, jump: false)
                record.observe(restored.simulation.debrisState, surfaceY: origin.y + Self.surfaceY)
                XCTAssertEqual(restored.sessionDigest, run.sessionDigest, "\(material), tick \(tick)")
                XCTAssertEqual(restored.simulation.debrisState, run.simulation.debrisState, "\(material), tick \(tick)")
            }
            XCTAssertGreaterThanOrEqual(record.highIds.count, 6, "\(material)")
        }
    }
}
