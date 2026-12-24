import XCTest
import GamePresentation
@testable import SimulationCore

/// Walks toward the guide corridor's center one row below the character and
/// falls down it; jumps when a sideways move has been blocked for four ticks.
/// In a sanctuary it walks to the exit hole while its feet are in hall rows
/// (through the hall floor) and to the undercroft floor's opening below them.
struct DescentController {
    let generator: StreamedWorldGenerator
    private var lastX: Int?
    private var lastHorizontal = 0
    private var blockedTicks = 0

    init(generator: StreamedWorldGenerator) {
        self.generator = generator
    }

    mutating func input(for character: FixtureCharacter) -> (horizontal: Int, jump: Bool) {
        let position = character.position
        blockedTicks = lastHorizontal != 0 && position.x == lastX ? blockedTicks + 1 : 0
        let offset = targetX(below: position) - FixtureCharacter.width / 2 - position.x
        let horizontal = abs(offset) <= 1 ? 0 : offset.signum()
        lastX = position.x
        lastHorizontal = horizontal
        return (horizontal, character.grounded && horizontal != 0 && blockedTicks >= 4)
    }

    /// The column the body center steers to from its bottom row `position.y`.
    private func targetX(below position: CellPosition) -> Int {
        let depth = -1 - position.y
        if let room = generator.sanctuaries.first(where: {
            ($0.crossingDepth - 30)...($0.crossingDepth + 33) ~= depth
        }) {
            return depth <= room.crossingDepth + 13 ? room.exitX : room.undercroftExitX
        }
        return generator.corridorCenterX(atY: position.y - 1)
    }
}

/// Walks one way along a gallery; jumps after four blocked ticks and holds
/// the jump (levitates) after twelve. Still grounded after eight blocked
/// ticks means the jump hit an overhang at the foot of the wall: it backs
/// off 8, 12, 16 or 4 ticks, then takes a running jump held until it lands.
struct GalleryController {
    private enum Phase {
        case walk
        case retreat(ticks: Int)
        case leap(jumped: Bool)
    }

    let direction: Int
    private var lastX: Int?
    private var blockedTicks = 0
    private var phase = Phase.walk
    private var retreats = 0

    init(direction: Int) {
        self.direction = direction
    }

    mutating func input(for character: FixtureCharacter) -> (horizontal: Int, jump: Bool, heldJump: Bool) {
        blockedTicks = character.position.x == lastX ? blockedTicks + 1 : 0
        lastX = character.position.x
        switch phase {
        case .retreat(let ticks):
            phase = ticks > 1 ? .retreat(ticks: ticks - 1) : .leap(jumped: false)
            return (-direction, false, false)
        case .leap(let jumped):
            if !jumped {
                phase = .leap(jumped: true)
                return (direction, character.grounded, true)
            }
            if !character.grounded {
                return (direction, false, true)
            }
            phase = .walk
            blockedTicks = 0
        case .walk:
            break
        }
        if character.grounded && blockedTicks >= 8 {
            retreats += 1
            phase = .retreat(ticks: 4 * (1 + retreats % 4))
            blockedTicks = 0
            return (-direction, false, false)
        }
        return (direction, character.grounded && blockedTicks >= 4, blockedTicks >= 12)
    }
}

/// `StreamedRun`: the start, the focus that follows the character, residency
/// around the character every tick, and the writers' resident-only rule.
final class StreamedRunTests: XCTestCase {
    /// Fixture seed for every run in this file (starts `.spawnPad`,
    /// `.corridor(depth:)` 1,000, 2,000, 2,048, 4,000 and 32,000, and
    /// `.gallery(band:)`). Chosen from the 0x5717_EA3D_0000_00xx family
    /// because its spawn room has a pad (0x…26 and 0x…2f have none and spawn
    /// airborne) and `GalleryController` walks its band-0 gallery 1,372 cells
    /// right from `galleryStartX` in 1,400 ticks without a back-off; 53 of
    /// the seeds 0x…00 to 0x…3f hold a breach or drop that stops a walker
    /// without one within 600 cells. The store round trip's walk back left,
    /// from about x 9,790 to chunk(P)'s reinstall near x 9,660, needs no
    /// back-off either.
    static let seed: UInt64 = 0x5717_EA3D_0000_0011

    private func assertWindowResident(_ resident: Set<ChunkPosition>, around center: CellPosition, radius: Int,
                                      _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        let missing = StreamedWorld.chunkWindow(around: center, radius: radius).positions
            .filter { !resident.contains($0) }
        XCTAssertTrue(missing.isEmpty, "\(message): \(missing.count) chunks not resident, e.g. \(missing.prefix(1))",
                      file: file, line: line)
    }

    /// The in-world chunks within `StreamedWorld.priorityLoadGap` of the view
    /// centered on `focus`: what a recenter makes resident.
    private func loadSet(focus: CellPosition) -> [ChunkPosition] {
        PriorityTestSupport.inWorld(PriorityTestSupport.grown(StreamedRunCamera.visibleChunks(focus: focus),
                                                              by: StreamedWorld.priorityLoadGap))
    }

    /// Full content of `chunk` as published, or all-empty when unallocated.
    private func published(_ run: StreamedRun, _ chunk: ChunkPosition) -> ChunkSnapshot {
        run.snapshot.chunks.chunk(at: chunk)
            ?? ChunkSnapshot(position: chunk, cells: [Material](repeating: .empty, count: SimulationGrid.cellCount))
    }

    private func cellIndex(_ cell: CellPosition, in chunk: ChunkPosition) -> Int {
        let size = SimulationGrid.chunkSize
        return (cell.y - chunk.y * size) * size + (cell.x - chunk.x * size)
    }

    // MARK: - Start

    func testSpawnOnPadInsideSpawnRoomAndResident() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed) { camera.residency(focus: $0) }
        let generator = run.world.generator
        let centerX = generator.corridorCenterX(atY: -41)
        XCTAssertEqual(run.currentTick, 0)
        XCTAssertEqual(run.character.position, run.spawn)
        for cell in run.character.bodyCells {
            XCTAssertTrue(StreamedWorldGenerator.spawnRoomDepth.contains(-1 - cell.y), "body cell \(cell) depth")
            XCTAssertLessThanOrEqual(abs(cell.x - centerX), StreamedWorldGenerator.spawnRoomHalfWidth)
            XCTAssertEqual(generator.material(at: cell), .empty)
        }
        for x in run.spawn.x..<(run.spawn.x + FixtureCharacter.width) {
            XCTAssertTrue(generator.material(at: CellPosition(x: x, y: run.spawn.y - 1)).blocksCharacter,
                          "the pad under column \(x) blocks")
        }
        let resident = run.residentChunks
        assertWindowResident(resident, around: run.character.cameraCenter, radius: StreamedWorld.visibleRadius,
                             "character window")
        XCTAssertEqual(resident, Set(loadSet(focus: run.focus)), "the visible chunks grown by the load gap")
        XCTAssertNoThrow(try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) })
        XCTAssertEqual(run.currentTick, 1)
        XCTAssertTrue(run.character.grounded, "the character stands on the pad")
        XCTAssertEqual(run.character.position, run.spawn)
    }

    func testInvalidStartsThrow() throws {
        var camera = StreamedRunCamera()
        for start: StreamedRun.Start in [.corridor(depth: 79), .corridor(depth: 32_001), .gallery(band: -1),
                                         .gallery(band: StreamedWorldGenerator.bandCount)] {
            XCTAssertThrowsError(try StreamedRun(seed: Self.seed, start: start,
                                                 residency: { camera.residency(focus: $0) })) { error in
                XCTAssertEqual(error as? StreamedRunError, .invalidStart(start))
            }
        }
        let corridor = try StreamedRun(seed: Self.seed, start: .corridor(depth: 80)) { camera.residency(focus: $0) }
        XCTAssertEqual(corridor.spawn.y, -81)
        XCTAssertEqual(corridor.spawn.x + 2, corridor.world.generator.corridorCenterX(atY: -81))
    }

    // MARK: - Biome name

    func testGalleryStartNamesItsBand() throws {
        for band in 0..<StreamedWorldGenerator.bandCount {
            var camera = StreamedRunCamera()
            let run = try StreamedRun(seed: Self.seed, start: .gallery(band: band)) { camera.residency(focus: $0) }
            XCTAssertEqual(run.biomeName, StreamedWorldGenerator.bandNames[band], "band \(band)")
        }
    }

    /// From a corridor start above boundary 1 the descent controller falls
    /// until the character's center leaves band 0; the name follows it.
    func testBiomeNameFollowsTheCharacterAcrossBoundaryOne() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed, start: .corridor(depth: 4_000)) { camera.residency(focus: $0) }
        run.testSetHealth(100_000) // measures streaming, not survival
        var controller = DescentController(generator: run.world.generator)
        XCTAssertEqual(run.biomeName, "Mossy Surface")
        while run.biomeName == "Mossy Surface", run.currentTick < 1_200 {
            let input = controller.input(for: run.character)
            try run.advance(horizontal: input.horizontal, jump: input.jump) { camera.residency(focus: $0) }
        }
        XCTAssertEqual(run.vitals.outcome, .playing)
        XCTAssertEqual(run.biomeName, "Collapsed Mine",
                       "tick \(run.currentTick), depth \(-1 - run.character.cameraCenter.y)")
        XCTAssertEqual(run.world.generator.band(at: run.character.cameraCenter), 1)
    }

    // MARK: - Focus follows the character

    /// From the spawn pad down the guide corridor, the descent controller
    /// crosses three generation-chunk rows; every tick the windows around the
    /// character (visible radius, and radius 5 for the camera's lag) and the
    /// focus are resident.
    func testDescentCrossesThreeGenerationChunks() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed) { camera.residency(focus: $0) }
        run.testSetHealth(100_000) // measures streaming, not survival
        var controller = DescentController(generator: run.world.generator)
        var generationRows: Set<Int> = [run.character.position.y >> 9]
        var reachedAt: Int?
        for tick in 1...2_400 {
            let input = controller.input(for: run.character)
            try run.advance(horizontal: input.horizontal, jump: input.jump) { camera.residency(focus: $0) }
            let resident = run.residentChunks
            let center = run.character.cameraCenter
            assertWindowResident(resident, around: center, radius: StreamedWorld.visibleRadius, "tick \(tick) character")
            assertWindowResident(resident, around: center, radius: 5, "tick \(tick) character radius 5")
            assertWindowResident(resident, around: run.focus, radius: StreamedWorld.visibleRadius, "tick \(tick) focus")
            generationRows.insert(run.character.position.y >> 9)
            if -1 - run.character.position.y >= 1_600 {
                reachedAt = tick
                break
            }
        }
        XCTAssertNotNil(reachedAt, "depth 1,600 within 2,400 ticks; reached \(-1 - run.character.position.y)")
        XCTAssertGreaterThanOrEqual(generationRows.count, 4, "crosses three generation-chunk boundaries")
        XCTAssertEqual(run.vitals.outcome, .playing)
    }

    func testGalleryWalk() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed, start: .gallery(band: 0)) { camera.residency(focus: $0) }
        run.testSetHealth(100_000) // measures streaming, not survival
        var controller = GalleryController(direction: 1)
        let startX = run.character.position.x
        var reachedAt: Int?
        for tick in 1...1_400 {
            let input = controller.input(for: run.character)
            try run.advance(horizontal: input.horizontal, jump: input.jump, heldJump: input.heldJump) {
                camera.residency(focus: $0)
            }
            let resident = run.residentChunks
            let center = run.character.cameraCenter
            assertWindowResident(resident, around: center, radius: StreamedWorld.visibleRadius, "tick \(tick) character")
            assertWindowResident(resident, around: run.focus, radius: StreamedWorld.visibleRadius, "tick \(tick) focus")
            if run.character.position.x - startX >= 700 {
                reachedAt = tick
                break
            }
        }
        XCTAssertNotNil(reachedAt, "700 cells right within 1,400 ticks; reached \(run.character.position.x - startX)")
        XCTAssertEqual(run.vitals.outcome, .playing)
    }

    /// Smoke test: random walking, jumping and levitating never moves the
    /// camera center or the focus faster than declared.
    func testFocusStepNeverExceedsDeclaredSpeed() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed, start: .corridor(depth: 1_000)) { camera.residency(focus: $0) }
        run.testSetHealth(100_000) // measures streaming, not survival
        var random = DeterministicShuffler(seed: 0x00AD_0E25)
        var center = run.character.cameraCenter
        var focus = run.focus
        for tick in 1...600 {
            let bits = random.next()
            try run.advance(horizontal: Int(bits % 3) - 1, jump: (bits >> 8) % 4 == 0, heldJump: (bits >> 16) % 3 == 0) {
                camera.residency(focus: $0)
            }
            let nextCenter = run.character.cameraCenter
            let nextFocus = run.focus
            XCTAssertLessThanOrEqual(abs(nextCenter.x - center.x), 1, "tick \(tick)")
            XCTAssertLessThanOrEqual(abs(nextCenter.y - center.y), 6, "tick \(tick)")
            XCTAssertLessThanOrEqual(max(abs(nextFocus.x - focus.x), abs(nextFocus.y - focus.y)),
                                     StreamedWorld.maxFocusStepPerTick, "tick \(tick)")
            center = nextCenter
            focus = nextFocus
        }
        XCTAssertEqual(run.vitals.outcome, .playing)
    }

    /// The character's fastest moves, on hand-built terrain: a 3-cell step-up
    /// and a jump in one tick (6 up, 1 across), and a fall at the velocity
    /// cap (3 down). Each stays within the focus speed the world accepts.
    func testFastestCharacterMovesStayWithinFocusSpeed() throws {
        let floorY = -5_002
        let stepX = 8_005
        var simulation = Simulation(seed: 42)
        for x in 7_990...8_040 {
            try simulation.enqueue(.init(tick: 1, position: CellPosition(x: x, y: floorY), material: .solid))
        }
        for y in (floorY + 1)...(floorY + FixtureCharacter.maximumStepHeight) {
            try simulation.enqueue(.init(tick: 1, position: CellPosition(x: stepX, y: y), material: .solid))
        }
        try simulation.advance(activeChunks: ChunkRegion(x: 0...0, y: 0...0))
        let snapshot = simulation.snapshot

        func step(_ character: inout FixtureCharacter, horizontal: Int, jump: Bool) throws
            -> (center: CellPosition, focus: CellPosition) {
            let center = character.cameraCenter
            let focus = StreamedRun.focus(forCameraCenter: center)
            try character.advance(snapshot: snapshot, horizontal: horizontal, jump: jump)
            let nextCenter = character.cameraCenter
            let nextFocus = StreamedRun.focus(forCameraCenter: nextCenter)
            return (CellPosition(x: nextCenter.x - center.x, y: nextCenter.y - center.y),
                    CellPosition(x: nextFocus.x - focus.x, y: nextFocus.y - focus.y))
        }

        var climber = FixtureCharacter(position: CellPosition(x: stepX - FixtureCharacter.width, y: floorY + 1))
        _ = try step(&climber, horizontal: 0, jump: false)
        XCTAssertTrue(climber.grounded)
        let climb = try step(&climber, horizontal: 1, jump: true)
        XCTAssertEqual(climb.center, CellPosition(x: 1, y: FixtureCharacter.maximumStepHeight + 3),
                       "step-up and jump in one tick")
        XCTAssertEqual(climb.focus, climb.center, "away from the world edges the focus is the camera center")
        XCTAssertLessThanOrEqual(max(abs(climb.focus.x), abs(climb.focus.y)), StreamedWorld.maxFocusStepPerTick)

        var faller = FixtureCharacter(position: CellPosition(x: 8_020, y: floorY + 200))
        var fastestFall = 0
        for _ in 0..<120 where !faller.grounded {
            let fall = try step(&faller, horizontal: 0, jump: false)
            XCTAssertEqual(fall.focus, fall.center)
            XCTAssertLessThanOrEqual(max(abs(fall.focus.x), abs(fall.focus.y)), StreamedWorld.maxFocusStepPerTick)
            fastestFall = max(fastestFall, -fall.center.y)
        }
        XCTAssertTrue(faller.grounded)
        XCTAssertEqual(faller.position.y, floorY + 1)
        XCTAssertEqual(fastestFall, 3, "the velocity cap is 3 cells per tick")
    }

    func testFocusClampsAtWorldEdges() throws {
        XCTAssertEqual(StreamedRun.viewEdgeCells, FixtureViewport.longEdgeCells)
        let cells = StreamedWorld.worldCells
        let edge = StreamedRun.viewEdgeCells
        XCTAssertEqual(StreamedRun.focus(forCameraCenter: CellPosition(x: cells.minX, y: cells.maxY)),
                       CellPosition(x: 254, y: -254))
        XCTAssertEqual(StreamedRun.focus(forCameraCenter: CellPosition(x: cells.maxX, y: cells.minY)),
                       CellPosition(x: 16_129, y: -32_513))
        let inside = CellPosition(x: 5_000, y: -5_000)
        XCTAssertEqual(StreamedRun.focus(forCameraCenter: inside), inside)
        for x in [cells.minX, cells.minX + 253, cells.minX + 254, 8_192, cells.maxX - 254, cells.maxX - 253, cells.maxX] {
            for y in [cells.minY, cells.minY + 254, cells.minY + 255, -16_000, cells.maxY - 254, cells.maxY - 253,
                      cells.maxY] {
                let focus = StreamedRun.focus(forCameraCenter: CellPosition(x: x, y: y))
                let view = FixtureViewport.visibleCellRange(center: focus, columns: edge, rows: edge)
                XCTAssertTrue(view.x.lowerBound >= cells.minX && view.x.upperBound <= cells.maxX, "(\(x), \(y))")
                XCTAssertTrue(view.y.lowerBound >= cells.minY && view.y.upperBound <= cells.maxY, "(\(x), \(y))")
                let unclampedView = FixtureViewport.visibleCellRange(center: CellPosition(x: x, y: y), columns: edge,
                                                                     rows: edge)
                if unclampedView.x.lowerBound >= cells.minX && unclampedView.x.upperBound <= cells.maxX {
                    XCTAssertEqual(focus.x, x, "a view inside the world is not clamped")
                }
                if unclampedView.y.lowerBound >= cells.minY && unclampedView.y.upperBound <= cells.maxY {
                    XCTAssertEqual(focus.y, y, "a view inside the world is not clamped")
                }
            }
        }

        // The spawn pad is within half a view of the top: the focus sits lower.
        var camera = StreamedRunCamera()
        let run = try StreamedRun(seed: Self.seed) { camera.residency(focus: $0) }
        XCTAssertGreaterThan(run.character.cameraCenter.y, -254)
        XCTAssertEqual(run.focus, CellPosition(x: run.character.cameraCenter.x, y: -254))
    }

    // MARK: - Writers

    func testPaintNonResidentDropsAndChangesNothing() throws {
        var paintedCamera = StreamedRunCamera()
        var twinCamera = StreamedRunCamera()
        var painted = try StreamedRun(seed: Self.seed, start: .corridor(depth: 2_000)) {
            paintedCamera.residency(focus: $0)
        }
        var twin = try StreamedRun(seed: Self.seed, start: .corridor(depth: 2_000)) { twinCamera.residency(focus: $0) }
        let focus = painted.focus
        let beyondKeep = StreamedRunCamera.visibleChunks(focus: focus).x.upperBound + StreamedWorld.priorityKeepGap + 1
        let far = CellPosition(x: SimulationGrid.chunkSize * beyondKeep, y: focus.y)
        XCTAssertFalse(painted.residentChunks.contains(ChunkPosition(cell: far)))
        XCTAssertFalse(try painted.paint(.sand, at: far))
        for _ in 0..<3 {
            try painted.advance(horizontal: 0, jump: false) { paintedCamera.residency(focus: $0) }
            try twin.advance(horizontal: 0, jump: false) { twinCamera.residency(focus: $0) }
        }
        XCTAssertEqual(painted.snapshot.digest, twin.snapshot.digest)
        XCTAssertEqual(painted.residentChunks, twin.residentChunks)
        XCTAssertEqual(painted.world.store, twin.world.store)
        XCTAssertFalse(painted.residentChunks.contains(ChunkPosition(cell: far)))
    }

    func testPaintResidentAppearsNextSnapshot() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed, start: .corridor(depth: 2_000)) { camera.residency(focus: $0) }
        let body = run.character.position
        XCTAssertFalse(try run.paint(.solid, at: body), "a blocking material in the body is refused")
        XCTAssertTrue(try run.paint(.water, at: body), "a non-blocking material in the body is painted")
        let target = CellPosition(x: body.x + FixtureCharacter.width + 4, y: body.y + 4)
        XCTAssertFalse(run.character.contains(target))
        XCTAssertEqual(try run.snapshot.material(at: target), .empty)
        XCTAssertTrue(try run.paint(.solid, at: target))
        XCTAssertEqual(try run.snapshot.material(at: target), .empty, "paints land on the next tick")
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        XCTAssertEqual(try run.snapshot.material(at: target), .solid)
        XCTAssertTrue(run.world.simulation.isExternallyModified(ChunkPosition(cell: target)))
    }

    func testCastChangesOnlyResidentChunks() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed, start: .corridor(depth: 2_000)) { camera.residency(focus: $0) }
        run.testSetHealth(100_000) // measures streaming, not survival
        let blueprint = try XCTUnwrap(RecipeRegistry.blueprintById["firebolt"])
        let beyondKeep = StreamedRunCamera.visibleChunks(focus: run.focus).x.upperBound
            + StreamedWorld.priorityKeepGap + 1
        let far = CellPosition(x: SimulationGrid.chunkSize * beyondKeep, y: run.focus.y)
        XCTAssertFalse(run.residentChunks.contains(ChunkPosition(cell: far)))
        XCTAssertEqual(run.castSpell(blueprint: blueprint, origin: far, toward: run.focus), 0)
        XCTAssertTrue(run.world.snapshot.projectiles.isEmpty)

        var controller = DescentController(generator: run.world.generator)
        var casts = 0
        for tick in 0..<240 {
            if tick % 20 == 0 {
                let center = run.character.cameraCenter
                let side = tick % 40 == 0 ? 1 : -1
                let origin = CellPosition(x: center.x + 4 * side, y: center.y)
                if run.castSpell(blueprint: blueprint, origin: origin,
                                 toward: CellPosition(x: center.x + 40 * side, y: center.y - 10)) != 0 {
                    casts += 1
                }
            }
            let input = controller.input(for: run.character)
            try run.advance(horizontal: input.horizontal, jump: input.jump) { camera.residency(focus: $0) }
            let fullKeys = run.snapshot.chunks.fullKeys
            XCTAssertTrue(fullKeys.isSubset(of: run.residentChunks),
                          "tick \(run.currentTick): \(fullKeys.subtracting(run.residentChunks)) not resident")
        }
        XCTAssertGreaterThan(casts, 0)
        XCTAssertEqual(run.vitals.outcome, .playing)
    }

    // MARK: - Store and residency mask

    /// A painted chunk is stored when the walk evicts it, leaving residency
    /// and the published chunks on the same tick, and comes back from the
    /// store on the walk back; an unpainted chunk comes back regenerated.
    func testStoreRoundTripThroughSession() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed, start: .gallery(band: 0)) { camera.residency(focus: $0) }
        run.testSetHealth(100_000) // measures streaming, not survival
        let generator = run.world.generator
        var settleTicks = 0
        while !run.character.grounded, settleTicks < 60 {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
            settleTicks += 1
        }
        XCTAssertTrue(run.character.grounded, "the gallery start lands within 60 ticks")

        // P: the lowest ceiling rock cell over the character whose eight
        // neighbours are rock, so the painted sand cannot move.
        let column = run.character.position.x + FixtureCharacter.width / 2
        func isEnclosedRock(_ cell: CellPosition) throws -> Bool {
            for dy in -1...1 {
                for dx in -1...1 {
                    if try run.snapshot.material(at: CellPosition(x: cell.x + dx, y: cell.y + dy)) != .solid {
                        return false
                    }
                }
            }
            return true
        }
        var candidate = CellPosition(x: column, y: run.character.position.y + FixtureCharacter.height)
        while try !isEnclosedRock(candidate), candidate.y < run.character.position.y + 200 {
            candidate = CellPosition(x: column, y: candidate.y + 1)
        }
        let p = candidate
        XCTAssertTrue(try isEnclosedRock(p), "a rock ceiling within 200 rows above the gallery floor")
        let pChunk = ChunkPosition(cell: p)
        XCTAssertTrue(try run.paint(.sand, at: p))
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        XCTAssertEqual(try run.snapshot.material(at: p), .sand)

        var right = GalleryController(direction: 1)
        var stored: ChunkSnapshot?
        for _ in 0..<2_000 {
            let input = right.input(for: run.character)
            let report = try run.advance(horizontal: input.horizontal, jump: input.jump, heldJump: input.heldJump) {
                camera.residency(focus: $0)
            }
            let resident = run.residentChunks.contains(pChunk)
            let isPublished = run.snapshot.chunks.fullKeys.contains(pChunk)
            XCTAssertEqual(resident, isPublished, "tick \(run.currentTick): residency and fullKeys agree on chunk(P)")
            if report.evicted.contains(pChunk) {
                XCTAssertFalse(resident)
                XCTAssertTrue(report.stored.contains(pChunk))
                stored = run.world.store.chunk(at: pChunk)
                break
            }
            XCTAssertTrue(resident)
        }
        let storedP = try XCTUnwrap(stored, "the walk right evicts chunk(P) into the store")
        XCTAssertGreaterThanOrEqual(run.world.store.count, 1)
        XCTAssertEqual(storedP.cells[cellIndex(p, in: pChunk)], .sand)

        var left = GalleryController(direction: -1)
        var back: StreamedWorld.StepReport?
        for _ in 0..<2_000 {
            let input = left.input(for: run.character)
            let report = try run.advance(horizontal: input.horizontal, jump: input.jump, heldJump: input.heldJump) {
                camera.residency(focus: $0)
            }
            if report.installedFromStore.contains(pChunk) {
                back = report
                break
            }
        }
        let reload = try XCTUnwrap(back, "the walk left reinstalls chunk(P) from the store")
        XCTAssertEqual(try run.snapshot.material(at: p), .sand)
        let reloaded = published(run, pChunk)
        XCTAssertTrue(reloaded.cells == storedP.cells, "chunk(P) cells equal the stored content")
        XCTAssertTrue(reloaded.thermalStates == storedP.thermalStates, "chunk(P) thermal equals the stored content")
        XCTAssertTrue(reloaded.velocityYQ8 == storedP.velocityYQ8)
        XCTAssertTrue(reloaded.travelRemainderQ8 == storedP.travelRemainderQ8)

        let fresh = reload.installed.filter { !reload.installedFromStore.contains($0) }
        let q = try XCTUnwrap(fresh.first { position in
            generator.simulationChunkContent(at: position).cells.contains { $0 != .empty }
        }, "the same step regenerates an unpainted, non-empty chunk")
        let regenerated = published(run, q)
        let generated = generator.simulationChunkContent(at: q)
        XCTAssertTrue(regenerated.cells == generated.cells && regenerated.thermalStates == generated.thermalStates,
                      "chunk Q equals its generated content")
        XCTAssertEqual(run.vitals.outcome, .playing)
    }

    /// A resident chunk emptied by paints leaves the published chunks but
    /// stays resident, and is reported removed that tick; a chunk beyond the
    /// keep gap of the view is in neither. Band 1's pockets are few enough
    /// that a chunk and its neighbors can hold no acting cell.
    func testResidencyMaskSemantics() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed, start: .gallery(band: 1)) { camera.residency(focus: $0) }
        let generator = run.world.generator
        for _ in 0..<8 {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        }
        let focusChunk = ChunkPosition(cell: run.focus)
        func acts(_ position: ChunkPosition) -> Bool {
            generator.simulationChunkContent(at: position).cells.contains { MaterialBehavior.acts(for: $0) }
        }
        var inert: ChunkPosition?
        search: for y in (focusChunk.y - 4)...(focusChunk.y + 4) {
            for x in (focusChunk.x - 4)...(focusChunk.x + 4) {
                let position = ChunkPosition(x: x, y: y)
                guard max(abs(x - focusChunk.x), abs(y - focusChunk.y)) >= 2,
                      run.snapshot.chunks.chunk(at: position) != nil, !acts(position) else { continue }
                var neighborsAct = false
                for dy in -1...1 {
                    for dx in -1...1 where (dx, dy) != (0, 0) {
                        neighborsAct = neighborsAct || acts(ChunkPosition(x: x + dx, y: y + dy))
                    }
                }
                if !neighborsAct {
                    inert = position
                    break search
                }
            }
        }
        let chunk = try XCTUnwrap(inert, "an inert, allocated chunk 2-4 chunks from the focus")
        let content = try XCTUnwrap(run.snapshot.chunks.chunk(at: chunk))
        let size = SimulationGrid.chunkSize
        var occupied = content.cells.indices.filter { content.cells[$0] != .empty }.map {
            CellPosition(x: chunk.x * size + $0 % size, y: chunk.y * size + $0 / size)
        }[...]
        while !occupied.isEmpty {
            XCTAssertTrue(run.snapshot.chunks.fullKeys.contains(chunk))
            for cell in occupied.prefix(Simulation.maxSpellCommandsPerTick) {
                XCTAssertTrue(try run.paint(.empty, at: cell))
            }
            occupied = occupied.dropFirst(Simulation.maxSpellCommandsPerTick)
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        }
        XCTAssertTrue(run.residentChunks.contains(chunk), "an emptied chunk stays resident")
        XCTAssertFalse(run.snapshot.chunks.fullKeys.contains(chunk), "an emptied chunk is not published")
        XCTAssertTrue(run.incrementalSnapshot.removed.contains(chunk), "an emptied chunk is removed this tick")

        let beyond = ChunkPosition(
            x: StreamedRunCamera.visibleChunks(focus: run.focus).x.upperBound + StreamedWorld.priorityKeepGap + 1,
            y: ChunkPosition(cell: run.focus).y)
        XCTAssertFalse(run.residentChunks.contains(beyond))
        XCTAssertFalse(run.snapshot.chunks.fullKeys.contains(beyond))
        XCTAssertFalse(run.incrementalSnapshot.removed.contains(beyond))
    }

    // MARK: - Priority residency

    /// A guide-corridor descent from depth 2,048 and a band-0 gallery
    /// traverse to the right.
    private enum ResidencyScript: CaseIterable {
        case descent
        case traverse

        var start: StreamedRun.Start {
            switch self {
            case .descent: return .corridor(depth: 2_048)
            case .traverse: return .gallery(band: 0)
            }
        }

        var ticks: Int {
            switch self {
            case .descent: return 300
            case .traverse: return 400
            }
        }
    }

    /// The input of a `ResidencyScript`: `DescentController` or
    /// `GalleryController(direction: 1)`.
    private struct ScriptDriver {
        private var descent: DescentController?
        private var gallery: GalleryController?

        init(_ script: ResidencyScript, generator: StreamedWorldGenerator) {
            switch script {
            case .descent: descent = DescentController(generator: generator)
            case .traverse: gallery = GalleryController(direction: 1)
            }
        }

        mutating func input(for character: FixtureCharacter) -> (horizontal: Int, jump: Bool, heldJump: Bool) {
            if var controller = descent {
                let input = controller.input(for: character)
                descent = controller
                return (input.horizontal, input.jump, false)
            }
            guard var controller = gallery else { preconditionFailure("a driver has one controller") }
            let input = controller.input(for: character)
            gallery = controller
            return input
        }
    }

    /// A streamed run on the focus-radius policy (`StreamedWorld.advance(focus:)`,
    /// radii and install cap of `StreamedWorld`), built from public API only,
    /// with `StreamedRun`'s focus clamp and step order.
    private struct FocusPolicyRun {
        private(set) var world: StreamedWorld
        private(set) var character: FixtureCharacter
        private(set) var focus: CellPosition
        private var snapshot: SimulationSnapshot

        init(seed: UInt64, start: StreamedRun.Start) throws {
            var world = try StreamedWorld(seed: seed)
            let spawn = try StreamedRun.startPosition(start, generator: world.generator)
            let character = FixtureCharacter(position: spawn)
            let focus = StreamedRun.focus(forCameraCenter: character.cameraCenter)
            _ = try world.recenter(on: focus)
            self.world = world
            self.character = character
            self.focus = focus
            snapshot = world.snapshot
        }

        mutating func advance(horizontal: Int, jump: Bool, heldJump: Bool) throws {
            var next = character
            try next.advance(snapshot: snapshot, horizontal: horizontal, jump: jump, heldJump: heldJump)
            let nextFocus = StreamedRun.focus(forCameraCenter: next.cameraCenter)
            _ = try world.advance(focus: nextFocus)
            character = next
            focus = nextFocus
            snapshot = world.snapshot
        }
    }

    /// Cells the drawn camera may lag the focus by on each axis.
    private static let cameraLagCells = 16

    /// The in-world chunks of the 509-cell view centered on `focus` grown by
    /// `cameraLagCells` on each side.
    private func grownView(focus: CellPosition) -> [ChunkPosition] {
        let view = StreamedRunCamera.viewport(focus: focus).visibleCellRange
        let lag = Self.cameraLagCells
        let low = ChunkPosition(cell: CellPosition(x: view.x.lowerBound - lag, y: view.y.lowerBound - lag))
        let high = ChunkPosition(cell: CellPosition(x: view.x.upperBound + lag, y: view.y.upperBound + lag))
        return PriorityTestSupport.inWorld(ChunkRegion(x: low.x...high.x, y: low.y...high.y))
    }

    private func chebyshevDistance(_ a: CellPosition, _ b: CellPosition) -> Int {
        max(abs(a.x - b.x), abs(a.y - b.y))
    }

    /// Every tick of both scripts, every chunk of the grown view is resident,
    /// and residency stays within the keep band of a 509-cell view (19 × 19
    /// chunks at most).
    func testPriorityRunKeepsGrownViewResident() throws {
        for script in ResidencyScript.allCases {
            var camera = StreamedRunCamera()
            var run = try StreamedRun(seed: Self.seed, start: script.start) { camera.residency(focus: $0) }
            var driver = ScriptDriver(script, generator: run.world.generator)
            var peak = run.residentChunks.count
            for tick in 1...script.ticks {
                let input = driver.input(for: run.character)
                try run.advance(horizontal: input.horizontal, jump: input.jump, heldJump: input.heldJump) {
                    camera.residency(focus: $0)
                }
                let resident = run.residentChunks
                let missing = grownView(focus: run.focus).filter { !resident.contains($0) }
                XCTAssertTrue(missing.isEmpty, "\(script) tick \(tick): \(missing.count) grown-view chunks not "
                              + "resident, e.g. \(missing.prefix(1))")
                peak = max(peak, resident.count)
            }
            XCTAssertLessThanOrEqual(peak, 361, "\(script)")
            XCTAssertLessThanOrEqual(peak, StreamedWorld.maxResidentSimulationChunks, "\(script)")
            let moved = chebyshevDistance(run.spawn, run.character.position)
            XCTAssertGreaterThanOrEqual(moved, 128, "\(script) moved \(moved) cells")
            print("priority \(script): peak resident \(peak), moved \(moved) cells")
        }
    }

    /// The run streams by the priority rule: the start makes exactly the
    /// load band resident; every tick keeps only the keep band and installs
    /// at most the priority cap, all inside the load band.
    func testRunFollowsPriorityPolicy() throws {
        for script in ResidencyScript.allCases {
            var camera = StreamedRunCamera()
            var run = try StreamedRun(seed: Self.seed, start: script.start) { camera.residency(focus: $0) }
            XCTAssertEqual(run.residentChunks, Set(loadSet(focus: run.focus)), "\(script) start")
            var driver = ScriptDriver(script, generator: run.world.generator)
            for tick in 1...script.ticks {
                let input = driver.input(for: run.character)
                try run.advance(horizontal: input.horizontal, jump: input.jump, heldJump: input.heldJump) {
                    camera.residency(focus: $0)
                }
                let visible = StreamedRunCamera.visibleChunks(focus: run.focus)
                let kept = run.residentChunks.filter {
                    StreamedWorld.chunkGap($0, to: visible) > StreamedWorld.priorityKeepGap
                }
                XCTAssertTrue(kept.isEmpty, "\(script) tick \(tick): resident beyond the keep gap \(kept.prefix(1))")
                let installed = run.lastReport.installed
                XCTAssertLessThanOrEqual(installed.count, StreamedWorld.maxPriorityInstallsPerTick,
                                         "\(script) tick \(tick)")
                let far = installed.filter { StreamedWorld.chunkGap($0, to: visible) > StreamedWorld.priorityLoadGap }
                XCTAssertTrue(far.isEmpty, "\(script) tick \(tick): installed beyond the load gap \(far)")
            }
        }
    }

    /// The same scripts on the focus-radius policy: ticks on which a chunk of
    /// the grown view is not resident. Pinned, so a change in either policy
    /// or script shows up here.
    func testFocusPolicyGrownViewHoleCount() throws {
        let expectedHoleTicks: [ResidencyScript: Int] = [.descent: 0, .traverse: 0]
        for script in ResidencyScript.allCases {
            var run = try FocusPolicyRun(seed: Self.seed, start: script.start)
            var driver = ScriptDriver(script, generator: run.world.generator)
            let spawn = run.character.position
            var holeTicks = 0
            var peak = run.world.residentChunks.count
            for _ in 1...script.ticks {
                let input = driver.input(for: run.character)
                try run.advance(horizontal: input.horizontal, jump: input.jump, heldJump: input.heldJump)
                let resident = run.world.residentChunks
                if grownView(focus: run.focus).contains(where: { !resident.contains($0) }) {
                    holeTicks += 1
                }
                peak = max(peak, resident.count)
            }
            let moved = chebyshevDistance(spawn, run.character.position)
            XCTAssertGreaterThanOrEqual(moved, 128, "\(script) moved \(moved) cells")
            print("focus policy \(script): \(holeTicks) ticks with a grown-view hole, peak resident \(peak), "
                  + "moved \(moved) cells")
            XCTAssertEqual(holeTicks, expectedHoleTicks[script], "\(script)")
        }
    }

    /// Residency that does not match the focus is rejected before any change:
    /// a visible region five chunks off, and a visible chunk not `.critical`.
    func testAdvanceRejectsStaleResidencyAndKeepsRun() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed, start: .corridor(depth: 2_048)) { camera.residency(focus: $0) }
        for _ in 0..<4 {
            try run.advance(horizontal: 1, jump: false) { camera.residency(focus: $0) }
        }
        let tick = run.currentTick
        let digest = run.snapshot.digest
        let character = run.character
        let resident = run.residentChunks
        let report = run.lastReport
        func assertUnchanged(_ message: String, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertEqual(run.currentTick, tick, message, file: file, line: line)
            XCTAssertEqual(run.snapshot.digest, digest, message, file: file, line: line)
            XCTAssertEqual(run.character, character, message, file: file, line: line)
            XCTAssertEqual(run.residentChunks, resident, message, file: file, line: line)
            XCTAssertEqual(run.lastReport, report, message, file: file, line: line)
        }

        var stale: ChunkRegion?
        XCTAssertThrowsError(try run.advance(horizontal: 1, jump: false) { focus in
            var probe = camera
            let input = probe.residency(focus: focus)
            let shifted = ChunkRegion(x: (input.visible.x.lowerBound + 5)...(input.visible.x.upperBound + 5),
                                      y: input.visible.y)
            stale = shifted
            return (shifted, input.priorities)
        }) { error in
            XCTAssertEqual(error as? StreamedWorldError, stale.map(StreamedWorldError.invalidVisibleRegion))
        }
        XCTAssertNotNil(stale)
        assertUnchanged("stale visible region")

        var focusChunk: ChunkPosition?
        XCTAssertThrowsError(try run.advance(horizontal: 1, jump: false) { focus in
            var probe = camera
            var input = probe.residency(focus: focus)
            let chunk = ChunkPosition(cell: focus)
            input.priorities[chunk] = .high
            focusChunk = chunk
            return input
        }) { error in
            XCTAssertEqual(error as? StreamedWorldError, focusChunk.map(StreamedWorldError.visibleChunkNotCritical))
        }
        XCTAssertNotNil(focusChunk)
        assertUnchanged("focus chunk not critical")
    }

    /// A start near the bottom of the world: the camera's priority map runs
    /// past the world's last chunk row, and only in-world chunks become
    /// resident.
    func testBottomEdgeStartKeepsOnlyInWorldChunks() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed, start: .corridor(depth: 32_000)) { camera.residency(focus: $0) }
        XCTAssertEqual(run.residentChunks, Set(loadSet(focus: run.focus)), "start")
        var controller = DescentController(generator: run.world.generator)
        var reachedEdge = false
        for tick in 1...300 {
            let input = controller.input(for: run.character)
            try run.advance(horizontal: input.horizontal, jump: input.jump) { camera.residency(focus: $0) }
            let outside = run.residentChunks.filter { !StreamedWorld.worldChunks.contains($0) }
            XCTAssertTrue(outside.isEmpty, "tick \(tick): resident outside the world \(outside.prefix(1))")
            let resident = run.residentChunks
            let missing = grownView(focus: run.focus).filter { !resident.contains($0) }
            XCTAssertTrue(missing.isEmpty, "tick \(tick): \(missing.count) grown-view chunks not resident")
            let keep = PriorityTestSupport.grown(StreamedRunCamera.visibleChunks(focus: run.focus),
                                                 by: StreamedWorld.priorityKeepGap)
            reachedEdge = reachedEdge || keep.y.lowerBound < StreamedWorld.worldChunks.y.lowerBound
        }
        XCTAssertTrue(reachedEdge, "the keep band reaches below the world; character at \(run.character.position)")
    }
}
