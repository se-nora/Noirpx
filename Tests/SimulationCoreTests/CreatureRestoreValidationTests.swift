import WorldTestSupport
import XCTest
@testable import SimulationCore

/// What `CaveRun.restore` accepts as a creature's segments and velocity, and
/// that no creature of a real run ever leaves those bounds.
final class CreatureRestoreValidationTests: XCTestCase {
    // MARK: - Rejected saves

    func testRestoreRejectsAWormWithoutSegments() throws {
        for kind in [Creature.Kind.smallWorm, .largeWorm] {
            try assertRestoreRejects(.creatureSegments, kind) { $0.segmentedBody = nil }
            try assertRestoreRejects(.creatureSegments, kind) {
                $0.segmentedBody = Creature.SegmentedBody(segments: [])
            }
            try assertRestoreRejects(.creatureSegments, kind) {
                $0.segmentedBody = Creature.SegmentedBody(segments: [])
                $0.remove()
            }
        }
    }

    func testRestoreRejectsAWormWithMoreSegmentsThanItsSpeciesHas() throws {
        for kind in [Creature.Kind.smallWorm, .largeWorm] {
            let most = species(for: kind).segmentCount
            try assertRestoreAccepts(kind) { $0.segmentedBody = Self.body(from: $0.position, count: most) }
            try assertRestoreAccepts(kind) { $0.segmentedBody = Self.body(from: $0.position, count: 1) }
            try assertRestoreRejects(.creatureSegments, kind) {
                $0.segmentedBody = Self.body(from: $0.position, count: most + 1)
            }
        }
    }

    func testRestoreRejectsASegmentOutsideTheCoordinateRange() throws {
        let limit = Simulation.coordinateBounds.upperBound
        for (x, y) in [(limit + 1, 0), (-limit - 1, 0), (0, limit + 1), (0, -limit - 1)] {
            try assertRestoreRejects(.creatureSegments, .smallWorm) {
                $0.segmentedBody = Creature.SegmentedBody(segments: [
                    Creature.WormSegment(position: $0.position),
                    Creature.WormSegment(position: CellPosition(x: x, y: y)),
                ])
            }
        }
    }

    func testRestoreRejectsSegmentsOnAnyOtherCreature() throws {
        for kind in [Creature.Kind.crawler, .bounder, .emberwing] {
            try assertRestoreRejects(.creatureSegments, kind) {
                $0.segmentedBody = Self.body(from: $0.position, count: 2)
            }
            try assertRestoreRejects(.creatureSegments, kind) {
                $0.segmentedBody = Creature.SegmentedBody(segments: [])
            }
        }
    }

    func testRestoreRejectsAVelocityLongerThanTheLongestMove() throws {
        for kind in [Creature.Kind.crawler, .bounder, .smallWorm] {
            let width = Int32(species(for: kind).width)
            for velocity in [SIMD2(width, 1), SIMD2(-width, -1)] {
                try assertRestoreAccepts(kind) { $0.velocity = velocity }
            }
            for velocity in [SIMD2(width + 1, 0), SIMD2(-width - 1, 0), SIMD2(0, 2), SIMD2(0, -2),
                             SIMD2(Int32.min, 0), SIMD2(0, Int32.min)] {
                try assertRestoreRejects(.creatureVelocity, kind) { $0.velocity = velocity }
            }
        }
    }

    // MARK: - Real creatures

    /// Every kind in a real cave, casters dead because no save holds a living
    /// one: whatever they do, the run's own save restores.
    func testASaveOfEveryKindRestoresWhileTheyMove() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 512, height: 256, level: 1)
        let home = run.character.position
        for (index, kind) in Creature.Kind.allCases.enumerated() {
            let position = CellPosition(x: home.x + 6 + 3 * index, y: home.y)
            let id = try XCTUnwrap(run.addCreature(kind: kind, at: position, direction: 1))
            if species(for: kind).wandConfig != nil { run.killCreature(id: id) }
        }
        let codec = SaveCodec()
        for round in 0..<6 {
            let state = try saveState(of: run)
            if round == 0 { XCTAssertEqual(Set(state.creatures.map(\.kind)), Set(Creature.Kind.allCases)) }
            let restored = try CaveRun.restore(from: codec.decodeRun(codec.encodeRun(state)))
            XCTAssertEqual(restored.sessionDigest, run.sessionDigest, "round \(round)")
            for _ in 0..<20 { try run.advance(horizontal: round % 2 == 0 ? 1 : -1, jump: false) }
        }
    }

    /// Drives every kind over stairs, or through sand for a worm, in every state
    /// that moves it, towards and away from a target near and far. A larger real
    /// step widens `Creature.longestMove`, not this test.
    func testNoCreatureMovesFurtherThanTheLongestMove() {
        for kind in Creature.Kind.allCases {
            let longest = Creature.longestMove(of: kind)
            var columns: UInt32 = 0, rows: UInt32 = 0
            for state in [Creature.State.wander, .chase, .fleeing] {
                for offset in [-60, -7, 7, 60] {
                    let fastest = fastestMove(of: kind, state, target: offset)
                    columns = max(columns, fastest.columns)
                    rows = max(rows, fastest.rows)
                }
            }
            XCTAssertLessThanOrEqual(Int(columns), longest.columns, "\(kind)")
            XCTAssertLessThanOrEqual(Int(rows), longest.rows, "\(kind)")
            XCTAssertGreaterThan(columns, 0, "\(kind) never moved")
            // Those that cross ledges take the longest move on these stairs.
            if Creature.followsPaths(kind) || species(for: kind).attackMode == .caster {
                XCTAssertEqual(Int(columns), longest.columns, "\(kind)")
                XCTAssertEqual(Int(rows), longest.rows, "\(kind)")
            }
        }
    }

    // MARK: - Helpers

    /// The largest velocity on each axis while a creature is kept in `state`,
    /// with its target `offset` columns away, over 400 ticks.
    private func fastestMove(of kind: Creature.Kind, _ state: Creature.State,
                             target offset: Int) -> (columns: UInt32, rows: UInt32) {
        let isWorm = species(for: kind).movementMode == .burrower
        let materialAt = { (cell: CellPosition) -> Material in isWorm ? .sand : Self.stairs(cell) }
        var creature = Creature(id: 1, kind: kind, position: CellPosition(x: 2, y: Self.floor(at: 2)),
                                direction: offset.signum())
        var columns: UInt32 = 0, rows: UInt32 = 0
        for _ in 0..<400 where creature.alive {
            creature.state = state
            let target = CellPosition(x: creature.position.x + offset, y: creature.position.y)
            if state == .chase, Creature.followsPaths(kind) {
                creature.currentPath = WaypointPath(waypoints: [creature.position], goal: target,
                                                    lastPathRequestTick: 0)
            }
            creature.advance(bounds: Simulation.coordinateBounds, materialAt: materialAt,
                             characterPosition: target, characterBody: .empty)
            columns = max(columns, creature.velocity.x.magnitude)
            rows = max(rows, creature.velocity.y.magnitude)
        }
        return (columns, rows)
    }

    /// Lowest empty row of a staircase that climbs three steps of 12 columns and
    /// comes down again, for ever.
    private static func floor(at x: Int) -> Int {
        let column = ((x % 96) + 96) % 96
        return (column < 48 ? column : 95 - column) / 12
    }

    private static func stairs(_ cell: CellPosition) -> Material {
        cell.y < floor(at: cell.x) ? .solid : .empty
    }

    private static func body(from head: CellPosition, count: Int) -> Creature.SegmentedBody {
        Creature.SegmentedBody(segments: (0..<count).map {
            Creature.WormSegment(position: CellPosition(x: head.x - $0, y: head.y))
        })
    }

    /// The save of a run whose one added creature was changed by `change`.
    private func state(with kind: Creature.Kind, _ change: (inout Creature) -> Void) throws -> RunSaveState {
        var run = try CaveRun(seed: DailyWorld.seed, width: 512, height: 256, level: 1)
        let position = CellPosition(x: run.character.position.x + 10, y: run.character.position.y)
        let id = try XCTUnwrap(run.addCreature(kind: kind, at: position, direction: 1))
        let index = try XCTUnwrap(run.creatures.firstIndex { $0.id == id })
        run.testMutateCreature(at: index, change)
        return try saveState(of: run)
    }

    private func assertRestoreRejects(_ field: SaveField, _ kind: Creature.Kind, line: UInt = #line,
                                      _ change: (inout Creature) -> Void) throws {
        let state = try state(with: kind, change)
        XCTAssertThrowsError(try CaveRun.restore(from: state), "\(kind)", line: line) { error in
            XCTAssertEqual(error as? SaveError, .invalidGameplayField(field), "\(kind)", line: line)
        }
    }

    private func assertRestoreAccepts(_ kind: Creature.Kind, line: UInt = #line,
                                      _ change: (inout Creature) -> Void) throws {
        let state = try state(with: kind, change)
        XCTAssertNoThrow(try CaveRun.restore(from: state), "\(kind)", line: line)
    }

    private func saveState(of run: CaveRun) throws -> RunSaveState {
        let wandRuntimes = run.wands.indices.map { index in
            WandController(wand: run.wands[index], manaPool: ManaPool(), seed: run.seed,
                           wandIndex: index).saveRuntimeState()
        }
        return try XCTUnwrap(run.makeSaveState(wandRuntime: wandRuntimes))
    }
}
