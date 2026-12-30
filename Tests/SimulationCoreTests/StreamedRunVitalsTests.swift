import WorldTestSupport
import XCTest
import GamePresentation
@testable import SimulationCore

/// `StreamedRun` vitals: Cave Run's contact and fall rules after the world
/// tick, only resident cells hurt, a dead character neither moves nor
/// writes, a throwing step changes nothing, and the character's body is the
/// world's `ownerBodyCells`. Every run streams through its own
/// `StreamedRunCamera`.
final class StreamedRunVitalsTests: XCTestCase {
    private let seed = StreamedRunTests.seed
    private let codec = StreamedRunCodec()

    /// Lava, acid and fire cells in the body, read as contact damage reads them.
    private func hazardCells(of run: StreamedRun) -> (lava: Int, acid: Int, fire: Int) {
        PlayerVitals.hazardCellCounts(origin: run.character.position) { run.contactMaterial(at: $0) }
    }

    private func cellIndex(_ cell: CellPosition, in chunk: ChunkPosition) -> Int {
        let size = SimulationGrid.chunkSize
        return (cell.y - chunk.y * size) * size + (cell.x - chunk.x * size)
    }

    /// Paints, for the next tick, `material` into the character's 5 × 9 body and
    /// a solid ring around it (77 cells). The ring keeps lava from flowing or
    /// throwing fire.
    private func paintPocket(_ material: Material, into run: inout StreamedRun) throws {
        let origin = run.character.position
        for y in (origin.y - 1)...(origin.y + FixtureCharacter.height) {
            for x in (origin.x - 1)...(origin.x + FixtureCharacter.width) {
                let cell = CellPosition(x: x, y: y)
                XCTAssertTrue(try run.paint(run.character.contains(cell) ? material : .solid, at: cell), "\(cell)")
            }
        }
    }

    /// The Cave Run twin of a lava `paintPocket`: an authored floor (y 0...9) and
    /// the body at (20, 10) full of lava inside a solid ring.
    private func makeCaveLavaPocket() throws -> CaveRun {
        let origin = CellPosition(x: 20, y: 10)
        var cells: [CellPosition: Material] = [:]
        for x in 0..<64 {
            for y in 0...9 { cells[CellPosition(x: x, y: y)] = .sanctuaryWall }
        }
        for y in origin.y...(origin.y + FixtureCharacter.height) {
            for x in (origin.x - 1)...(origin.x + FixtureCharacter.width) {
                let inBody = (origin.x..<(origin.x + FixtureCharacter.width)).contains(x)
                    && y < origin.y + FixtureCharacter.height
                cells[CellPosition(x: x, y: y)] = inBody ? .lava : .solid
            }
        }
        return try CaveRun.authored(seed: 7, width: 64, height: 96, cells: cells, playerPosition: origin)
    }

    /// A `.corridor(depth: 1_000)` run at `hitPoints` with a painted shaft
    /// under the spawn (empty inside, solid walls, an 11-cell solid slab
    /// `slabDepth` rows down), advanced until the character lands on the slab.
    /// The fall distance is `slabDepth - 3` (the fall starts counting 2 rows
    /// below an airborne spawn). The corridor floor is 27 rows down; the
    /// default 37 opens it up for a 34-cell fall. `camera` streams the run.
    private func makeLandedRun(hitPoints: Int = 100, slabDepth: Int = 37,
                               camera: inout StreamedRunCamera) throws -> StreamedRun {
        var run = try StreamedRun(seed: seed, start: .corridor(depth: 1_000)) { camera.residency(focus: $0) }
        run.testSetHealth(hitPoints)
        // A save drops creatures, so the exact-resume fixtures run without them.
        run.testDisableCreatures()
        let slabY = run.spawn.y - slabDepth
        let left = run.spawn.x - 3
        let right = run.spawn.x + FixtureCharacter.width + 2
        for y in slabY..<run.spawn.y {
            for x in left...right {
                let wall = y == slabY || x == left || x == right
                XCTAssertTrue(try run.paint(wall ? .solid : .empty, at: CellPosition(x: x, y: y)))
            }
        }
        for _ in 0..<120 where !run.character.landedThisTick {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        }
        XCTAssertTrue(run.character.landedThisTick, "lands within 120 ticks")
        XCTAssertEqual(run.character.position, CellPosition(x: run.spawn.x, y: slabY + 1), "lands on the slab")
        return run
    }

    // MARK: - Parity with Cave Run

    func testFallParityWithCaveRun() throws {
        var camera = StreamedRunCamera()
        let run = try makeLandedRun(camera: &camera)
        XCTAssertEqual(run.character.lastLandingFallDistance, 34)
        XCTAssertEqual(run.vitals.healthThousandths, 98_000)
        XCTAssertEqual(run.vitals.lastDamageCause, .fallDamage)
        XCTAssertEqual(run.vitals.outcome, .playing)

        // The same drop onto an authored floor (y 0...9).
        let drop = run.spawn.y - run.character.position.y
        var cells: [CellPosition: Material] = [:]
        for x in 0..<64 {
            for y in 0...9 { cells[CellPosition(x: x, y: y)] = .sanctuaryWall }
        }
        var cave = try CaveRun.authored(seed: 7, width: 64, height: 96, cells: cells,
                                        playerPosition: CellPosition(x: 20, y: 10 + drop))
        for _ in 0..<120 where !cave.character.landedThisTick {
            try cave.advance(horizontal: 0, jump: false)
        }
        XCTAssertTrue(cave.character.landedThisTick)
        XCTAssertEqual(cave.character.position.y, 10)
        XCTAssertEqual(cave.character.lastLandingFallDistance, run.character.lastLandingFallDistance)
        XCTAssertEqual(cave.healthThousandths, run.vitals.healthThousandths)
        XCTAssertEqual(cave.lastDamageCause, run.vitals.lastDamageCause)
    }

    /// A fall of `PlayerVitals.safeFallCells` costs nothing.
    func testSafeFallCostsNoHealth() throws {
        var camera = StreamedRunCamera()
        let run = try makeLandedRun(slabDepth: 27, camera: &camera)
        XCTAssertEqual(run.character.lastLandingFallDistance, 24)
        XCTAssertEqual(run.vitals.healthThousandths, 100_000)
        XCTAssertNil(run.vitals.lastDamageCause)
        XCTAssertEqual(run.vitals.outcome, .playing)
    }

    /// The first tick in a body full of lava kills a 1 HP character of lava in
    /// both runs. At full health Cave Run also burns: its contact sets the
    /// burning status, which deals its first tick on the same tick
    /// (`advancePlayerStatuses`). `StreamedRun` has no statuses, so that
    /// status damage is excluded explicitly.
    func testLethalFirstTickLavaParity() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: seed) { camera.residency(focus: $0) }
        try paintPocket(.lava, into: &run)
        run.testSetHealth(1)
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        var cave = try makeCaveLavaPocket()
        cave.testSetHealth(1)
        try cave.advance(horizontal: 0, jump: false)

        let streamedCells = hazardCells(of: run)
        let caveCells = CaveRun.hazardCellCounts(origin: cave.character.position) {
            cave.simulation.materialForGameplay(at: $0)
        }
        XCTAssertEqual(streamedCells.lava, 45)
        XCTAssertEqual(caveCells.lava, streamedCells.lava)
        XCTAssertEqual(caveCells.acid, streamedCells.acid)
        XCTAssertEqual(caveCells.fire, streamedCells.fire)
        XCTAssertEqual(run.vitals.outcome, .died)
        XCTAssertEqual(run.vitals.causeOfDeath, .lava)
        XCTAssertEqual(cave.outcome, .died)
        XCTAssertEqual(cave.causeOfDeath, .lava)
        XCTAssertEqual(run.vitals.healthThousandths, cave.healthThousandths)

        var livingCamera = StreamedRunCamera()
        var living = try StreamedRun(seed: seed) { livingCamera.residency(focus: $0) }
        try paintPocket(.lava, into: &living)
        try living.advance(horizontal: 0, jump: false) { livingCamera.residency(focus: $0) }
        var livingCave = try makeCaveLavaPocket()
        try livingCave.advance(horizontal: 0, jump: false)
        let streamedDelta = 100_000 - living.vitals.healthThousandths
        let caveDelta = 100_000 - livingCave.healthThousandths
        XCTAssertEqual(streamedDelta, 45 * 142)
        XCTAssertEqual(caveDelta,
                       streamedDelta + CaveRun.statusDamageThousandths(potency: CaveRun.materialBurningPotency))
        XCTAssertEqual(living.vitals.lastDamageCause, .lava)
    }

    // MARK: - Contact

    func testLavaPocketDamagesEveryTickThenStopsAfterRemoval() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: seed) { camera.residency(focus: $0) }
        try paintPocket(.lava, into: &run)
        for tick in 1...2 {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
            let cells = hazardCells(of: run)
            XCTAssertEqual(cells.lava, 45, "tick \(tick)")
            XCTAssertEqual(cells.acid + cells.fire, 0, "tick \(tick)")
            XCTAssertEqual(run.vitals.healthThousandths, 100_000 - tick * 6_390, "tick \(tick)")
            XCTAssertEqual(run.vitals.lastDamageCause, .lava)
        }

        for cell in run.character.bodyCells {
            XCTAssertTrue(try run.paint(.empty, at: cell))
        }
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        let health = run.vitals.healthThousandths
        XCTAssertEqual(health, 100_000 - 2 * 6_390, "the removal tick deals nothing")
        for tick in 1...3 {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
            let cells = hazardCells(of: run)
            XCTAssertEqual(cells.lava + cells.acid + cells.fire, 0, "tick \(tick) after removal")
            XCTAssertEqual(run.vitals.healthThousandths, health, "tick \(tick) after removal")
            XCTAssertEqual(run.vitals.lastDamageCause, .lava)
        }
    }

    /// Fire costs the same per tick however many cells touch.
    func testFirePocketDamagesAtTheFlatRateAndSetsFireCause() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: seed) { camera.residency(focus: $0) }
        try paintPocket(.fire, into: &run)
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        let cells = hazardCells(of: run)
        XCTAssertGreaterThanOrEqual(cells.fire, 2)
        XCTAssertEqual(cells.lava + cells.acid, 0)
        XCTAssertEqual(run.vitals.healthThousandths, 100_000 - 33)
        XCTAssertEqual(run.vitals.lastDamageCause, .fire)
    }

    /// Acid costs per touching cell.
    func testAcidPocketDamagesPerCellAndSetsAcidCause() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: seed) { camera.residency(focus: $0) }
        try paintPocket(.acid, into: &run)
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        let cells = hazardCells(of: run)
        XCTAssertGreaterThanOrEqual(cells.acid, 2)
        XCTAssertEqual(cells.lava + cells.fire, 0)
        XCTAssertEqual(run.vitals.healthThousandths, 100_000 - cells.acid * 236)
        XCTAssertEqual(run.vitals.lastDamageCause, .acid)
    }

    /// A cell outside the resident chunks never hurts: neither generated
    /// lava the world has not installed nor painted lava held in the store.
    func testNonResidentLavaIsNoHazard() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: DailyWorld.seed, start: .gallery(band: 6)) { camera.residency(focus: $0) }
        let generator = run.world.generator
        func residentLava() -> CellPosition? {
            let size = SimulationGrid.chunkSize
            for chunk in run.residentChunks {
                guard let content = run.snapshot.chunks.chunk(at: chunk) else { continue }
                for index in content.cells.indices where content.cells[index] == .lava {
                    let cell = CellPosition(x: chunk.x * size + index % size, y: chunk.y * size + index / size)
                    if generator.material(at: cell) == .lava { return cell }
                }
            }
            return nil
        }
        var control = residentLava()
        for _ in 0..<120 where control == nil {
            try run.advance(horizontal: 1, jump: false) { camera.residency(focus: $0) }
            control = residentLava()
        }
        let lava = try XCTUnwrap(control, "resident generated lava within 120 ticks of the walk east")
        XCTAssertEqual(run.contactMaterial(at: lava), .lava)
        XCTAssertEqual(generator.material(at: lava), .lava)

        // A body-sized window of generated lava ten chunks east of the focus.
        let size = SimulationGrid.chunkSize
        let depths = StreamedWorldGenerator.nominalDepths(band: 6)
        let minX = run.focus.x + size * (StreamedWorld.keepRadius + 2)
        let rect = SimulationCore.CellRect(minX: minX, minY: -1 - depths.upperBound,
                                           maxX: minX + 511, maxY: -1 - depths.lowerBound)
        let width = rect.maxX - rect.minX + 1
        let materials = generator.materials(in: rect)
        func generated(_ cell: CellPosition) -> Material {
            materials[(cell.y - rect.minY) * width + (cell.x - rect.minX)]
        }
        var window: CellPosition?
        search: for index in materials.indices where materials[index] == .lava {
            let origin = CellPosition(x: rect.minX + index % width, y: rect.minY + index / width)
            guard origin.x + FixtureCharacter.width - 1 <= rect.maxX,
                  origin.y + FixtureCharacter.height - 1 <= rect.maxY else { continue }
            if PlayerVitals.hazardCellCounts(origin: origin, materialAt: generated).lava >= 2 {
                window = origin
                break search
            }
        }
        let origin = try XCTUnwrap(window, "a body-sized window with two generated lava cells in band 6")
        let body = FixtureCharacter(position: origin).bodyCells
        for cell in body {
            XCTAssertFalse(run.world.isResident(ChunkPosition(cell: cell)), "\(cell)")
            XCTAssertEqual(run.contactMaterial(at: cell), .empty, "\(cell)")
        }
        XCTAssertGreaterThanOrEqual(
            PlayerVitals.hazardCellCounts(origin: origin) { generator.material(at: $0) }.lava, 2)
        let contact = PlayerVitals.hazardCellCounts(origin: origin) { run.contactMaterial(at: $0) }
        XCTAssertEqual(contact.lava, 0)
        XCTAssertEqual(contact.acid, 0)
        XCTAssertEqual(contact.fire, 0)

        // Painted lava, enclosed in a corridor wall, evicted into the store.
        var walkerCamera = StreamedRunCamera()
        var walker = try StreamedRun(seed: seed, start: .corridor(depth: 1_000)) { walkerCamera.residency(focus: $0) }
        walker.testSetHealth(100_000)
        let row = walker.spawn.y + 4
        func enclosedPair(_ x: Int) throws -> Bool {
            for y in (row - 2)...(row + 2) {
                for column in (x - 2)...(x + 3) {
                    if try walker.snapshot.material(at: CellPosition(x: column, y: y)) != .solid { return false }
                }
            }
            return true
        }
        var wallX = walker.spawn.x + FixtureCharacter.width + 2
        while try !enclosedPair(wallX), wallX < walker.spawn.x + 300 {
            wallX += 1
        }
        XCTAssertTrue(try enclosedPair(wallX), "a corridor wall within 300 cells east of the spawn")
        let painted = [CellPosition(x: wallX, y: row), CellPosition(x: wallX + 1, y: row)]
        let chunk = ChunkPosition(cell: painted[0])
        XCTAssertEqual(ChunkPosition(cell: painted[1]), chunk)
        for cell in painted {
            XCTAssertTrue(try walker.paint(.lava, at: cell))
        }
        try walker.advance(horizontal: 0, jump: false) { walkerCamera.residency(focus: $0) }
        for cell in painted {
            XCTAssertEqual(walker.contactMaterial(at: cell), .lava, "resident painted lava reads as lava")
        }
        var controller = DescentController(generator: walker.world.generator)
        for _ in 0..<2_400 where walker.world.isResident(chunk) || walker.world.store.chunk(at: chunk) == nil {
            let input = controller.input(for: walker.character)
            try walker.advance(horizontal: input.horizontal, jump: input.jump, heldJump: input.heldJump) { walkerCamera.residency(focus: $0) }
        }
        let stored = try XCTUnwrap(walker.world.store.chunk(at: chunk), "the descent stores the painted chunk")
        XCTAssertFalse(walker.world.isResident(chunk))
        XCTAssertEqual(walker.vitals.outcome, .playing)
        for cell in painted {
            XCTAssertEqual(stored.cells[cellIndex(cell, in: chunk)], .lava, "\(cell) is stored as lava")
            XCTAssertEqual(walker.contactMaterial(at: cell), .empty, "\(cell) is not resident")
        }
    }

    // MARK: - Death

    /// A dead run keeps ticking and still asks for residency once per step.
    func testDeadCharacterIgnoresInputsAndKeepsVitals() throws {
        var camera = StreamedRunCamera()
        var run = try makeLandedRun(hitPoints: 1, camera: &camera)
        XCTAssertEqual(run.vitals.outcome, .died)
        XCTAssertEqual(run.vitals.causeOfDeath, .fallDamage)
        XCTAssertEqual(run.vitals.lastDamageCause, .fallDamage)
        XCTAssertEqual(run.vitals.healthThousandths, 0)
        let character = run.character
        let vitals = run.vitals
        let tick = run.currentTick
        var residencyCalls = 0
        for _ in 0..<30 {
            try run.advance(horizontal: 1, jump: true, heldJump: true) { focus in
                residencyCalls += 1
                return camera.residency(focus: focus)
            }
        }
        XCTAssertEqual(residencyCalls, 30)
        XCTAssertEqual(run.character, character)
        XCTAssertEqual(run.vitals, vitals)
        XCTAssertEqual(run.currentTick, tick + 30)

        var livingCamera = StreamedRunCamera()
        var living = try makeLandedRun(camera: &livingCamera)
        let start = living.character.position
        for _ in 0..<30 {
            try living.advance(horizontal: 1, jump: true, heldJump: true) { livingCamera.residency(focus: $0) }
        }
        XCTAssertNotEqual(living.character.position, start, "the same inputs move a living character")
    }

    /// A dead run's writers write nothing: after one tick the dead run that
    /// tried every writer equals the one that tried none, while the same
    /// writes change a living run.
    func testDeadRunWritesNothing() throws {
        let blueprint = try XCTUnwrap(RecipeRegistry.blueprintById["firebolt"])
        func paintTarget(_ run: StreamedRun) -> CellPosition {
            CellPosition(x: run.character.position.x + FixtureCharacter.width + 3, y: run.character.position.y + 4)
        }
        func strokeEnds(_ run: StreamedRun) -> (CellPosition, CellPosition) {
            let position = run.character.position
            return (CellPosition(x: position.x - 6, y: position.y + 6), CellPosition(x: position.x - 2, y: position.y + 6))
        }
        func blastCenter(_ run: StreamedRun) -> CellPosition {
            CellPosition(x: run.character.position.x + 2, y: run.character.position.y - 3)
        }
        func castTarget(_ run: StreamedRun) -> CellPosition {
            CellPosition(x: run.character.cameraCenter.x + 40, y: run.character.cameraCenter.y + 10)
        }

        var livingCamera = StreamedRunCamera()
        var untouchedCamera = StreamedRunCamera()
        var triedCamera = StreamedRunCamera()
        var idleCamera = StreamedRunCamera()
        var living = try makeLandedRun(camera: &livingCamera)
        var untouched = try makeLandedRun(camera: &untouchedCamera)
        var tried = try makeLandedRun(hitPoints: 1, camera: &triedCamera)
        var idle = try makeLandedRun(hitPoints: 1, camera: &idleCamera)
        XCTAssertEqual(tried.vitals.outcome, .died)
        XCTAssertEqual(tried.snapshot.digest, idle.snapshot.digest)

        XCTAssertTrue(try living.paint(.sand, at: paintTarget(living)))
        let livingStroke = strokeEnds(living)
        try living.enqueuePaintStroke(from: livingStroke.0, to: livingStroke.1, radius: 1, material: .water)
        XCTAssertTrue(try living.enqueuePaintedBlast(center: blastCenter(living), radius: 2))
        XCTAssertNotEqual(living.castSpell(blueprint: blueprint, origin: living.character.cameraCenter,
                                           toward: castTarget(living)), 0)

        XCTAssertFalse(try tried.paint(.sand, at: paintTarget(tried)))
        let triedStroke = strokeEnds(tried)
        try tried.enqueuePaintStroke(from: triedStroke.0, to: triedStroke.1, radius: 1, material: .water)
        XCTAssertFalse(try tried.enqueuePaintedBlast(center: blastCenter(tried), radius: 2))
        XCTAssertEqual(tried.castSpell(blueprint: blueprint, origin: tried.character.cameraCenter,
                                       toward: castTarget(tried)), 0)

        try living.advance(horizontal: 0, jump: false) { livingCamera.residency(focus: $0) }
        try untouched.advance(horizontal: 0, jump: false) { untouchedCamera.residency(focus: $0) }
        try tried.advance(horizontal: 0, jump: false) { triedCamera.residency(focus: $0) }
        try idle.advance(horizontal: 0, jump: false) { idleCamera.residency(focus: $0) }
        XCTAssertEqual(tried.snapshot.digest, idle.snapshot.digest)
        XCTAssertEqual(tried.world.store, idle.world.store)
        XCTAssertTrue(tried.snapshot.projectiles.isEmpty)
        XCTAssertNotEqual(living.snapshot.digest, untouched.snapshot.digest)
    }

    // MARK: - Save and resume

    /// A hurt, living run saves its vitals and, decoded and streamed through a
    /// fresh camera, ticks on exactly as the run it came from.
    func testDamagedLivingRunRoundTrips() throws {
        var camera = StreamedRunCamera()
        var run = try makeLandedRun(camera: &camera)
        XCTAssertEqual(run.vitals.outcome, .playing)
        XCTAssertEqual(run.vitals.healthThousandths, 98_000)
        XCTAssertEqual(run.vitals.lastDamageCause, .fallDamage)
        XCTAssertNil(run.vitals.causeOfDeath)

        let bytes = try codec.encode(run, wands: .streamedRunStart(seed: run.seed))
        var decoded = try codec.decode(bytes).run
        decoded.testDisableCreatures()
        XCTAssertEqual(try codec.encode(decoded, wands: .streamedRunStart(seed: decoded.seed)), bytes)
        XCTAssertEqual(decoded.vitals, run.vitals)

        var decodedCamera = StreamedRunCamera()
        for tick in 1...60 {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
            try decoded.advance(horizontal: 0, jump: false) { decodedCamera.residency(focus: $0) }
            XCTAssertEqual(decoded.vitals, run.vitals, "tick \(tick)")
            XCTAssertEqual(decoded.stateDigest, run.stateDigest, "tick \(tick)")
        }
    }

    func testDeadRunRoundTrips() throws {
        var camera = StreamedRunCamera()
        let run = try makeLandedRun(hitPoints: 1, camera: &camera)
        XCTAssertEqual(run.vitals.outcome, .died)

        let bytes = try codec.encode(run, wands: .streamedRunStart(seed: run.seed))
        let decoded = try codec.decode(bytes).run
        XCTAssertEqual(try codec.encode(decoded, wands: .streamedRunStart(seed: decoded.seed)), bytes)
        XCTAssertEqual(decoded.vitals, run.vitals)
        XCTAssertEqual(decoded.stateDigest, run.stateDigest)
        XCTAssertEqual(decoded.character, run.character)
    }

    /// A restored dead run stays dead: it keeps ticking as the saved run does,
    /// at zero health with the same cause of death.
    func testDeadRunResumes() throws {
        var camera = StreamedRunCamera()
        var run = try makeLandedRun(hitPoints: 1, camera: &camera)
        let cause = try XCTUnwrap(run.vitals.causeOfDeath)
        var decoded = try codec.decode(try codec.encode(run, wands: .streamedRunStart(seed: run.seed))).run
        decoded.testDisableCreatures()

        var decodedCamera = StreamedRunCamera()
        for tick in 1...60 {
            try run.advance(horizontal: 1, jump: true, heldJump: true) { camera.residency(focus: $0) }
            try decoded.advance(horizontal: 1, jump: true, heldJump: true) { decodedCamera.residency(focus: $0) }
            XCTAssertEqual(decoded.stateDigest, run.stateDigest, "tick \(tick)")
        }
        XCTAssertEqual(decoded.vitals.outcome, .died)
        XCTAssertEqual(decoded.vitals.healthThousandths, 0)
        XCTAssertEqual(decoded.vitals.causeOfDeath, cause)
        XCTAssertEqual(decoded.character, run.character)
    }

    // MARK: - Step atomicity and the owner body

    /// Steps `run` with the camera's visible region shifted five chunks east,
    /// which the world rejects, and checks the step changed nothing.
    private func assertStaleStepChangesNothing(_ run: inout StreamedRun, camera: StreamedRunCamera,
                                               _ message: String,
                                               file: StaticString = #filePath, line: UInt = #line) {
        let character = run.character
        let vitals = run.vitals
        let tick = run.currentTick
        let digest = run.snapshot.digest
        let stateDigest = run.stateDigest
        let ownerBody = run.world.ownerBodyCells
        var stale: ChunkRegion?
        XCTAssertThrowsError(try run.advance(horizontal: 0, jump: false) { focus in
            var probe = camera
            let input = probe.residency(focus: focus)
            let shifted = ChunkRegion(x: (input.visible.x.lowerBound + 5)...(input.visible.x.upperBound + 5),
                                      y: input.visible.y)
            stale = shifted
            return (shifted, input.priorities)
        }, message, file: file, line: line) { error in
            XCTAssertEqual(error as? StreamedWorldError, stale.map(StreamedWorldError.invalidVisibleRegion),
                           message, file: file, line: line)
        }
        XCTAssertNotNil(stale, message, file: file, line: line)
        XCTAssertEqual(run.character, character, message, file: file, line: line)
        XCTAssertEqual(run.vitals, vitals, message, file: file, line: line)
        XCTAssertEqual(run.currentTick, tick, message, file: file, line: line)
        XCTAssertEqual(run.snapshot.digest, digest, message, file: file, line: line)
        XCTAssertEqual(run.stateDigest, stateDigest, message, file: file, line: line)
        XCTAssertEqual(run.world.ownerBodyCells, ownerBody, message, file: file, line: line)
    }

    /// A step whose streaming throws (here a stale visible region) leaves the
    /// character, vitals, tick, snapshot, state digest and `ownerBodyCells` as
    /// they were, while the same step with the camera's residency then moves
    /// a falling character or costs health in a lava pocket.
    func testThrowingStepChangesNoVitalsOrOwnerBody() throws {
        var camera = StreamedRunCamera()
        var falling = try StreamedRun(seed: seed, start: .corridor(depth: 1_000)) { camera.residency(focus: $0) }
        for _ in 0..<2 {
            try falling.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        }
        let fallingCharacter = falling.character
        assertStaleStepChangesNothing(&falling, camera: camera, "falling")
        XCTAssertEqual(falling.world.ownerBodyCells, fallingCharacter.bodyCells)
        try falling.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        XCTAssertNotEqual(falling.character, fallingCharacter, "the step moves the character")
        XCTAssertEqual(falling.world.ownerBodyCells, falling.character.bodyCells)
        XCTAssertNotEqual(falling.world.ownerBodyCells, fallingCharacter.bodyCells)

        var pocketCamera = StreamedRunCamera()
        var pocket = try StreamedRun(seed: seed) { pocketCamera.residency(focus: $0) }
        try paintPocket(.lava, into: &pocket)
        assertStaleStepChangesNothing(&pocket, camera: pocketCamera, "lava pocket")
        try pocket.advance(horizontal: 0, jump: false) { pocketCamera.residency(focus: $0) }
        XCTAssertEqual(pocket.vitals.healthThousandths, 100_000 - 6_390, "the step costs lava damage")
        XCTAssertEqual(pocket.vitals.lastDamageCause, .lava)
    }

    func testOwnerBodyCellsFollowCharacter() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: seed, start: .corridor(depth: 1_000)) { camera.residency(focus: $0) }
        run.testSetHealth(100_000)
        XCTAssertTrue(run.world.simulation.ownerBodyCells.isEmpty, "no tick has run")
        var controller = DescentController(generator: run.world.generator)
        var positions: Set<CellPosition> = []
        for tick in 1...60 {
            let input = controller.input(for: run.character)
            try run.advance(horizontal: input.horizontal, jump: input.jump, heldJump: input.heldJump) { camera.residency(focus: $0) }
            XCTAssertEqual(run.world.simulation.ownerBodyCells, run.character.bodyCells, "tick \(tick)")
            positions.insert(run.character.position)
        }
        XCTAssertGreaterThan(positions.count, 1, "the character moved")
    }
}
