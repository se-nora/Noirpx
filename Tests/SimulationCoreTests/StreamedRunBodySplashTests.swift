import GamePresentation
import XCTest
@testable import SimulationCore

/// Body splashes in the real `StreamedRun`, in a room at negative rows of the
/// streamed world.
final class StreamedRunBodySplashTests: DebrisSaveTestCase {
    /// The room's lower left cell; it fills two chunks each way.
    private static let origin = CellPosition(x: 128, y: -1_024)
    private static let surfaceY = origin.y + BodySplashRoom.surfaceY
    private static let startX = origin.x + 62

    private func room(_ bed: Material, depth: Int = 12, hasLedge: Bool = false) -> BodySplashRoom {
        BodySplashRoom(bed: bed, depth: depth, width: 128, hasLedge: hasLedge)
    }

    /// A run in `room` with the character's feet `feet` rows above the surface
    /// row.
    private func makeRun(_ room: BodySplashRoom, feet: Int, x: Int = startX, hitPoints: Int = 100) throws -> StreamedRun {
        let origin = ChunkPosition(cell: Self.origin)
        let contents = [(0, 0), (1, 0), (0, 1), (1, 1)].map { chunkX, chunkY in
            let cells = (0..<SimulationGrid.cellCount).map { index in
                room.material(x: chunkX * 64 + index % 64, y: chunkY * 64 + index / 64)
            }
            return ChunkSnapshot(position: ChunkPosition(x: origin.x + chunkX, y: origin.y + chunkY), cells: cells,
                                 thermalStates: cells.map { MaterialBehavior.forMaterial($0).initialThermalState(ambient: 0) })
        }
        let character = FixtureCharacter(position: CellPosition(x: x, y: Self.surfaceY + feet))
        var run = try streamedRun(character: character, contents: contents)
        run.testDisableCreatures()
        run.testSetHealth(hitPoints)
        return run
    }

    private func step(_ run: inout StreamedRun, _ camera: inout StreamedRunCamera, horizontal: Int = 0,
                      jump: Bool = false) throws {
        try run.advance(horizontal: horizontal, jump: jump) { camera.residency(focus: $0) }
    }

    private func debris(_ run: StreamedRun) -> DebrisState { run.world.simulation.debrisState }

    /// Advances until a step has queued a throw; the ticks it took.
    @discardableResult
    private func advanceUntilThrow(_ run: inout StreamedRun, _ camera: inout StreamedRunCamera, _ label: String,
                                   horizontal: Int = 0, line: UInt = #line) throws -> Int {
        var ticks = 0
        while ticks < 200 && debris(run).queuedThrows.isEmpty {
            XCTAssertEqual(debris(run), DebrisState(), label, line: line)
            try step(&run, &camera, horizontal: horizontal)
            ticks += 1
        }
        XCTAssertEqual(debris(run).queuedThrows.count, 2, "one throw on each side, \(label)", line: line)
        return ticks
    }

    func testJumpShortDropAndLongFallSplashWaterAndOil() throws {
        for material in [Material.water, .oil] {
            for entry in PoolEntry.allCases {
                let label = "\(entry) into \(material)"
                var camera = StreamedRunCamera()
                var run = try makeRun(room(material, hasLedge: entry == .jump), feet: entry.fallCells ?? 1,
                                      x: entry == .jump ? Self.origin.x + 8 : Self.startX)
                if entry == .jump {
                    for _ in 0..<3 { try step(&run, &camera) }
                    XCTAssertTrue(run.character.grounded)
                    try step(&run, &camera, horizontal: 1, jump: true)
                }
                try advanceUntilThrow(&run, &camera, label, horizontal: entry == .jump ? 1 : 0)
                let limit = debris(run).queuedThrows.reduce(0) { $0 + $1.cellLimit }
                var record = SplashRecord()
                for _ in 0..<30 {
                    try step(&run, &camera)
                    record.observe(debris(run), surfaceY: Self.surfaceY)
                }
                XCTAssertGreaterThanOrEqual(record.highIds.count, 6, label)
                XCTAssertLessThanOrEqual(record.ids.count, limit, "one entry, one splash: \(label)")
                XCTAssertEqual(run.vitals.outcome, .playing, label)
            }
        }
    }

    /// Pools one, two and twelve rows deep are each hit exactly once by a fall
    /// of any height.
    func testEntryThrowsExactlyOnceFromEveryHeight() throws {
        var wrong: [String] = []
        for material in [Material.water, .oil] {
            for depth in [1, 2, 12] {
                for fallCells in 5...30 {
                    var camera = StreamedRunCamera()
                    var run = try makeRun(room(material, depth: depth), feet: fallCells)
                    let firstId = debris(run).nextId
                    var splashes = 0
                    var limit = 0
                    for _ in 0..<60 {
                        try step(&run, &camera)
                        let queued = debris(run).queuedThrows
                        if !queued.isEmpty {
                            splashes += 1
                            limit += queued.reduce(0) { $0 + $1.cellLimit }
                        }
                    }
                    let thrown = Int(debris(run).nextId - firstId)
                    if splashes != 1 || thrown == 0 || thrown > limit {
                        wrong.append("\(material) depth \(depth) fall \(fallCells): "
                                     + "\(splashes) splashes, \(thrown) thrown, limit \(limit)")
                    }
                    XCTAssertLessThan(run.character.position.y, Self.surfaceY + 1,
                                      "\(material) depth \(depth) fall \(fallCells) entered")
                }
            }
        }
        XCTAssertEqual(wrong, [])
    }

    func testHardSandLandingThrowsBesideFeet() throws {
        var camera = StreamedRunCamera()
        var run = try makeRun(room(.sand), feet: 28)
        try advanceUntilThrow(&run, &camera, "sand")
        XCTAssertTrue(run.character.landedThisTick)
        XCTAssertEqual(run.character.lastLandingFallDistance, 25)
        let resting = CellPosition(x: Self.startX, y: Self.surfaceY + 1)
        let bodyColumns = resting.x..<resting.x + FixtureCharacter.width
        var record = SplashRecord()
        for tick in 1...30 {
            try step(&run, &camera)
            if tick == 1 {
                let columns = debris(run).particles.map {
                    FixedPoint(x: $0.position.x - $0.velocity.x, y: $0.position.y).cell().x
                }
                XCTAssertGreaterThanOrEqual(columns.count, 8)
                XCTAssertFalse(columns.contains(where: bodyColumns.contains))
            }
            record.observe(debris(run), surfaceY: Self.surfaceY)
            XCTAssertEqual(run.character.position, resting, "tick \(tick)")
            for x in bodyColumns {
                XCTAssertEqual(run.contactMaterial(at: CellPosition(x: x, y: Self.surfaceY)), .sand, "tick \(tick)")
            }
        }
        XCTAssertGreaterThanOrEqual(record.highIds.count, 6)
    }

    /// The same landing splashes under a survivor. The dead character keeps
    /// its landing flags while the world goes on.
    func testFatalLandingAndDeadCharacterThrowNothing() throws {
        for room in [room(.sand), room(.water, depth: 1)] {
            func land(hitPoints: Int, _ camera: inout StreamedRunCamera) throws -> StreamedRun {
                var run = try makeRun(room, feet: 40, hitPoints: hitPoints)
                for _ in 0..<100 where !run.character.landedThisTick {
                    XCTAssertEqual(debris(run), DebrisState())
                    try step(&run, &camera)
                }
                XCTAssertTrue(run.character.landedThisTick)
                return run
            }
            var survivorCamera = StreamedRunCamera()
            let survivor = try land(hitPoints: 100, &survivorCamera)
            XCTAssertEqual(survivor.vitals.outcome, .playing)
            XCTAssertEqual(debris(survivor).queuedThrows.count, 2, "\(room.bed)")

            var camera = StreamedRunCamera()
            var dead = try land(hitPoints: 1, &camera)
            XCTAssertEqual(dead.vitals.causeOfDeath, .fallDamage)
            for tick in 0..<30 {
                XCTAssertEqual(dead.vitals.outcome, .died)
                XCTAssertTrue(dead.character.landedThisTick)
                XCTAssertEqual(debris(dead), DebrisState(), "\(room.bed), \(tick) ticks after the landing")
                try step(&dead, &camera, horizontal: 1, jump: true)
            }
        }
    }

    /// Saved on the tick that queued the throws and restored with another
    /// worker count, a run goes on as if it had never been saved.
    func testReplayMatchesAfterSaveBetweenQueueAndApply() throws {
        for material in [Material.water, .sand] {
            var camera = StreamedRunCamera()
            var run = try makeRun(room(material), feet: 40)
            try advanceUntilThrow(&run, &camera, "\(material)")

            var restored = try streamedCodec.decode(try streamedCodec.encode(run, wands: Self.wand), workers: 4).run
            restored.testDisableCreatures()
            XCTAssertEqual(debris(restored), debris(run))
            XCTAssertEqual(restored.stateDigest, run.stateDigest)
            var restoredCamera = camera
            var record = SplashRecord()
            for tick in 1...100 {
                try step(&run, &camera)
                try step(&restored, &restoredCamera)
                record.observe(debris(restored), surfaceY: Self.surfaceY)
                XCTAssertEqual(restored.stateDigest, run.stateDigest, "\(material), tick \(tick)")
                XCTAssertEqual(debris(restored), debris(run), "\(material), tick \(tick)")
            }
            XCTAssertGreaterThanOrEqual(record.highIds.count, 6, "\(material)")
        }
    }

    /// A step that fails adds no throw and takes none away, so the retry goes
    /// on as if it had never failed.
    func testFailedStepQueuesNoThrow() throws {
        func assertFailedStepChangesNothing(_ run: inout StreamedRun, _ camera: StreamedRunCamera,
                                            line: UInt = #line) {
            let before = (debris: debris(run), character: run.character, digest: run.stateDigest)
            XCTAssertThrowsError(try run.advance(horizontal: 0, jump: false) { focus in
                var probe = camera
                return (probe.residency(focus: focus).visible, [:])
            }, line: line)
            XCTAssertEqual(debris(run), before.debris, line: line)
            XCTAssertEqual(run.character, before.character, line: line)
            XCTAssertEqual(run.stateDigest, before.digest, line: line)
        }
        var referenceCamera = StreamedRunCamera()
        var reference = try makeRun(room(.water), feet: 40)
        let throwTick = try advanceUntilThrow(&reference, &referenceCamera, "reference")

        var camera = StreamedRunCamera()
        var run = try makeRun(room(.water), feet: 40)
        for _ in 1..<throwTick { try step(&run, &camera) }
        assertFailedStepChangesNothing(&run, camera)
        XCTAssertEqual(debris(run), DebrisState(), "the failed entry throws nothing")

        try step(&run, &camera)
        XCTAssertEqual(debris(run), debris(reference))
        assertFailedStepChangesNothing(&run, camera)
        XCTAssertEqual(debris(run).queuedThrows.count, 2, "the throws of the entry stay queued")
        for tick in 1...30 {
            try step(&run, &camera)
            try step(&reference, &referenceCamera)
            XCTAssertEqual(run.stateDigest, reference.stateDigest, "tick \(tick)")
            XCTAssertEqual(debris(run), debris(reference), "tick \(tick)")
        }
    }
}
