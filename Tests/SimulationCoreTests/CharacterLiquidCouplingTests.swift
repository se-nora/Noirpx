import XCTest
@testable import SimulationCore

/// The liquid current push in `FixtureCharacter.advance`: while the character is
/// airborne with its body centre in a liquid, a quarter of that chunk's flow
/// moves it through two Q8 carries, X in whole cells, Y in whole quarter-cells
/// added to `verticalRemainder`.
final class CharacterLiquidCouplingTests: XCTestCase {
    private static let originChunk = ChunkPosition(x: 0, y: 0)
    /// One cell per tick of drag on an axis (the cap).
    private static let fullPush: Int16 = 1024

    // MARK: - Helpers

    /// Paints `cells` on tick 1 of `Simulation(seed: 42)` with no chunk active,
    /// so the cells are written and nothing moves, then rebuilds the snapshot
    /// with `flows`.
    private func snapshot(cells: [CellPosition: Material], flows: [ChunkFlowVelocity]) throws -> SimulationSnapshot {
        var simulation = Simulation(seed: 42)
        for position in cells.keys.sorted(by: { ($0.y, $0.x) < ($1.y, $1.x) }) {
            try simulation.enqueue(SimulationCommand(tick: 1, position: position, material: cells[position]!))
        }
        try simulation.advance(activeChunks: ChunkRegion(x: 100...100, y: 100...100))
        return withFlows(simulation.snapshot, flows)
    }

    /// `snapshot` with its chunk flows replaced by `flows`, sorted by
    /// (chunkY, chunkX) as `liquidVelocity(at:)` binary-searches them.
    private func withFlows(_ snapshot: SimulationSnapshot, _ flows: [ChunkFlowVelocity]) -> SimulationSnapshot {
        SimulationSnapshot(tick: snapshot.tick, seed: snapshot.seed, randomState: snapshot.randomState,
                           chunks: snapshot.chunks, blastFlash: snapshot.blastFlash,
                           projectiles: snapshot.projectiles, debris: snapshot.debris,
                           rigidBodies: snapshot.rigidBodies,
                           chunkFlows: flows.sorted { ($0.position.y, $0.position.x) < ($1.position.y, $1.position.x) })
    }

    /// Solid at (x, 0) for x 0...20 and `liquid` at x 8...16, y 1...63, then
    /// `overrides`. Everything lies in chunk (0, 0).
    private func liquidCells(_ liquid: Material = .water,
                             overrides: [CellPosition: Material] = [:]) -> [CellPosition: Material] {
        var cells: [CellPosition: Material] = [:]
        for x in 0...20 {
            cells[CellPosition(x: x, y: 0)] = .solid
        }
        for y in 1...63 {
            for x in 8...16 {
                cells[CellPosition(x: x, y: y)] = liquid
            }
        }
        cells.merge(overrides) { _, override in override }
        return cells
    }

    /// `liquidCells` with `flow` as chunk (0, 0)'s entry, or no entry for nil.
    private func liquidWorld(flow: FlowVelocity?, liquid: Material = .water,
                             overrides: [CellPosition: Material] = [:]) throws -> SimulationSnapshot {
        try snapshot(cells: liquidCells(liquid, overrides: overrides),
                     flows: flow.map { [ChunkFlowVelocity(position: Self.originChunk, velocity: $0)] } ?? [])
    }

    /// Airborne at (10, 20) rising at 12 qc/tick: over 22 ticks its cumulative
    /// qc stays at or above 0 and peaks at +66, it touches nothing and its
    /// centre stays in `liquidCells`' liquid.
    private var hop: FixtureCharacter {
        FixtureCharacter(position: CellPosition(x: 10, y: 20), grounded: false, verticalVelocity: 12,
                         verticalRemainder: 0)
    }

    /// Standing on the floor of `liquidCells`.
    private var standing: FixtureCharacter {
        FixtureCharacter(position: CellPosition(x: 10, y: 1), grounded: true, verticalVelocity: 0,
                         verticalRemainder: 0)
    }

    /// Height in quarter-cells.
    private func qc(_ character: FixtureCharacter) -> Int {
        4 * character.position.y + character.verticalRemainder
    }

    private func advance(_ character: inout FixtureCharacter, on snapshot: SimulationSnapshot, ticks: Int,
                         jump: Bool = false) throws {
        for _ in 0..<ticks {
            try character.advance(snapshot: snapshot, horizontal: 0, jump: jump)
        }
    }

    // MARK: - Drag formula

    func testDragFormulaTable() {
        let table: [(flow: Int, drag: Int)] = [
            (0, 0), (3, 0), (255, 63), (256, 64), (1023, 255), (1024, 256), (1027, 256), (2048, 256),
        ]
        for (flow, drag) in table {
            XCTAssertEqual(FixtureCharacter.liquidDragQ8(flowQ8: flow), drag, "flow \(flow)")
            XCTAssertEqual(FixtureCharacter.liquidDragQ8(flowQ8: -flow), -drag, "flow \(-flow)")
        }
    }

    // MARK: - Which cells push

    func testEverySevenLiquidPushes() throws {
        let liquids = Material.allCases.filter(\.isLiquid)
        XCTAssertEqual(liquids.count, 7)
        for liquid in liquids {
            XCTAssertFalse(liquid.blocksCharacter, "\(liquid)")
            let world = try liquidWorld(flow: FlowVelocity(dx: Self.fullPush, dy: 0), liquid: liquid)
            var character = hop
            try advance(&character, on: world, ticks: 1)
            XCTAssertEqual(character.position.x, 11, "\(liquid)")
        }
    }

    /// The centre cell alone holds the material, in an otherwise empty chunk
    /// with a full-push flow entry: no push, except for the water control.
    func testSteamFirePitchAndEmptyDoNotPush() throws {
        let centre = hop.cameraCenter
        let flow = FlowVelocity(dx: Self.fullPush, dy: Self.fullPush)
        func pushed(_ material: Material, flow: FlowVelocity?) throws -> FixtureCharacter {
            var cells = liquidCells(overrides: [:]).filter { $0.value == .solid }
            cells[centre] = material
            let world = try snapshot(cells: cells, flows: flow.map {
                [ChunkFlowVelocity(position: Self.originChunk, velocity: $0)]
            } ?? [])
            var character = hop
            try advance(&character, on: world, ticks: 1)
            return character
        }
        for material in [Material.steam, .fire, .pitch, .empty] {
            XCTAssertFalse(material.isLiquid, "\(material)")
            XCTAssertEqual(try pushed(material, flow: flow), try pushed(material, flow: nil), "\(material)")
        }
        let control = try pushed(.water, flow: flow)
        XCTAssertEqual(control.position.x, 11, "water at the centre pushes")
        XCTAssertNotEqual(control, try pushed(.water, flow: nil))
    }

    func testCentreNotLiquidGivesNoPushEvenWhenBodyCellsAreLiquid() throws {
        let centre = hop.cameraCenter
        var dryColumn: [CellPosition: Material] = [:]
        for y in 1...63 {
            dryColumn[CellPosition(x: centre.x, y: y)] = .empty
        }
        let flow = FlowVelocity(dx: Self.fullPush, dy: Self.fullPush)
        let flowing = try liquidWorld(flow: flow, overrides: dryColumn)
        let still = try liquidWorld(flow: nil, overrides: dryColumn)
        XCTAssertEqual(flowing.liquidVelocity(at: centre), .zero)
        XCTAssertEqual(flowing.liquidVelocity(at: CellPosition(x: centre.x - 1, y: centre.y)), flow)
        var character = hop
        var twin = hop
        for tick in 1...22 {
            try character.advance(snapshot: flowing, horizontal: 0, jump: false)
            try twin.advance(snapshot: still, horizontal: 0, jump: false)
            XCTAssertEqual(character, twin, "tick \(tick)")
        }
    }

    // MARK: - Grounded and airborne

    func testGroundedGetsNoPushAndResetsRemainders() throws {
        let world = try liquidWorld(flow: FlowVelocity(dx: Self.fullPush, dy: Self.fullPush))
        var character = standing
        character.liquidRemainderXQ8 = 200
        character.liquidRemainderYQ8 = 50
        for tick in 1...5 {
            try character.advance(snapshot: world, horizontal: 0, jump: false)
            XCTAssertTrue(character.grounded, "tick \(tick)")
            XCTAssertEqual(character.position, CellPosition(x: 10, y: 1), "tick \(tick)")
            XCTAssertEqual(character.liquidRemainderXQ8, 0, "tick \(tick)")
            XCTAssertEqual(character.liquidRemainderYQ8, 0, "tick \(tick)")
        }
    }

    /// The jump consumed this tick makes the character airborne before the push.
    func testJumpTickIsPushed() throws {
        let flowing = try liquidWorld(flow: FlowVelocity(dx: Self.fullPush, dy: Self.fullPush))
        let still = try liquidWorld(flow: nil)
        var character = standing
        var twin = standing
        try advance(&character, on: flowing, ticks: 1, jump: true)
        try advance(&twin, on: still, ticks: 1, jump: true)
        XCTAssertFalse(character.grounded)
        XCTAssertEqual(character.verticalVelocity, 12)
        XCTAssertEqual(twin.verticalVelocity, 12)
        // 12 qc of jump plus 4 qc of push: 16 qc = 4 cells.
        XCTAssertEqual(character.position, CellPosition(x: 11, y: 5))
        XCTAssertEqual(twin.position, CellPosition(x: 10, y: 4))
    }

    // MARK: - Horizontal carry

    func testRemainderAccumulatesToWholeCells() throws {
        let world = try liquidWorld(flow: FlowVelocity(dx: 64, dy: 0))
        var character = hop
        try advance(&character, on: world, ticks: 15)
        XCTAssertEqual(character.position.x, 10)
        XCTAssertEqual(character.liquidRemainderXQ8, 240)
        try advance(&character, on: world, ticks: 1)
        XCTAssertEqual(character.position.x, 11)
        XCTAssertEqual(character.liquidRemainderXQ8, 0)
    }

    func testLeftwardRemainderAccumulatesToWholeCells() throws {
        let world = try liquidWorld(flow: FlowVelocity(dx: -64, dy: 0))
        var character = hop
        try advance(&character, on: world, ticks: 15)
        XCTAssertEqual(character.position.x, 10)
        XCTAssertEqual(character.liquidRemainderXQ8, -240)
        try advance(&character, on: world, ticks: 1)
        XCTAssertEqual(character.position.x, 9)
        XCTAssertEqual(character.liquidRemainderXQ8, 0)
    }

    /// Ticks 7-9 hold a negative carry above -256 without a move: the division
    /// truncates toward zero, where floor division would move at tick 7.
    func testFlowReversalNetsThroughZeroTruncatingTowardZero() throws {
        let right = try liquidWorld(flow: FlowVelocity(dx: 256, dy: 0))
        let left = try liquidWorld(flow: FlowVelocity(dx: -256, dy: 0))
        let expected = [64, 128, 192, 128, 64, 0, -64, -128, -192, 0]
        var character = hop
        for tick in 1...10 {
            try character.advance(snapshot: tick <= 3 ? right : left, horizontal: 0, jump: false)
            XCTAssertEqual(character.liquidRemainderXQ8, expected[tick - 1], "tick \(tick)")
            XCTAssertEqual(character.position.x, tick <= 9 ? 10 : 9, "tick \(tick)")
        }
    }

    func testZeroDragTickResetsRemainder() throws {
        let flowing = try liquidWorld(flow: FlowVelocity(dx: 64, dy: 0))
        let belowOneDrag = try liquidWorld(flow: FlowVelocity(dx: 3, dy: 0))
        let noEntry = try liquidWorld(flow: nil)
        var character = hop
        try advance(&character, on: flowing, ticks: 10)
        XCTAssertEqual(character.liquidRemainderXQ8, 160)
        try advance(&character, on: belowOneDrag, ticks: 1)
        XCTAssertEqual(character.liquidRemainderXQ8, 0, "a flow too weak for any drag resets")
        try advance(&character, on: flowing, ticks: 10)
        XCTAssertEqual(character.liquidRemainderXQ8, 160)
        try advance(&character, on: noEntry, ticks: 1)
        XCTAssertEqual(character.liquidRemainderXQ8, 0, "a chunk without a flow entry resets")
        XCTAssertEqual(character.position.x, 10, "no carry reached a whole cell")
    }

    func testPushStopsAtRockWithoutClipping() throws {
        var rockColumn: [CellPosition: Material] = [:]
        for y in 1...63 {
            rockColumn[CellPosition(x: hop.position.x + FixtureCharacter.width + 1, y: y)] = .solid
        }
        // dx 1020: drag 255, just under one cell per tick.
        let world = try liquidWorld(flow: FlowVelocity(dx: 1020, dy: 0), overrides: rockColumn)
        let expected: [(x: Int, carry: Int)] = [(10, 255), (11, 254), (11, 0), (11, 255), (11, 0)]
        var character = hop
        for tick in 1...22 {
            try character.advance(snapshot: world, horizontal: 0, jump: false)
            if tick <= expected.count {
                XCTAssertEqual(character.position.x, expected[tick - 1].x, "tick \(tick)")
                XCTAssertEqual(character.liquidRemainderXQ8, expected[tick - 1].carry, "tick \(tick)")
            }
            XCTAssertLessThanOrEqual(character.position.x, 11, "tick \(tick)")
            for cell in character.bodyCells {
                XCTAssertFalse(try world.material(at: cell).blocksCharacter, "tick \(tick) \(cell)")
            }
        }
    }

    func testPushStopsAtWorldBound() throws {
        let bounds = Simulation.coordinateBounds
        for direction in [1, -1] {
            let edge = direction > 0 ? bounds.upperBound : bounds.lowerBound
            var cells: [CellPosition: Material] = [:]
            for offset in 0...20 {
                cells[CellPosition(x: edge - direction * offset, y: 0)] = .solid
            }
            for y in 1...63 {
                for offset in 0...8 {
                    cells[CellPosition(x: edge - direction * offset, y: y)] = .water
                }
            }
            // dx +/-1020: drag +/-255, so the carry left after a blocked move is visible.
            let flow = FlowVelocity(dx: Int16(direction * 1020), dy: 0)
            let chunks = Set(cells.keys.map { SimulationGrid.locate($0).0 })
            let world = try snapshot(cells: cells,
                                     flows: chunks.map { ChunkFlowVelocity(position: $0, velocity: flow) })
            // Two cells of room: the body's outer column ends on the bound.
            let start = direction > 0 ? edge - FixtureCharacter.width + 1 - 2 : edge + 2
            let stop = direction > 0 ? edge - FixtureCharacter.width + 1 : edge
            let expected: [(x: Int, carry: Int)] = [
                (start, 255), (start + direction, 254), (stop, 253), (stop, 0), (stop, 255), (stop, 0),
            ]
            var character = FixtureCharacter(position: CellPosition(x: start, y: 20), grounded: false,
                                             verticalVelocity: 12, verticalRemainder: 0)
            for tick in 1...expected.count {
                try character.advance(snapshot: world, horizontal: 0, jump: false)
                XCTAssertEqual(character.position.x, expected[tick - 1].x, "direction \(direction) tick \(tick)")
                XCTAssertEqual(character.liquidRemainderXQ8, direction * expected[tick - 1].carry,
                               "direction \(direction) tick \(tick)")
            }
        }
    }

    /// A walk into a one-cell step climbs it; the push on a jump tick against
    /// the same step does not.
    func testPushNeverStepsUp() throws {
        let step = [CellPosition(x: standing.position.x + FixtureCharacter.width, y: 1): Material.solid]
        let flowing = try liquidWorld(flow: FlowVelocity(dx: Self.fullPush, dy: 0), overrides: step)
        let still = try liquidWorld(flow: nil, overrides: step)
        var walker = standing
        try walker.advance(snapshot: still, horizontal: 1, jump: false)
        XCTAssertEqual(walker.position, CellPosition(x: 11, y: 2), "the walk steps up")
        var character = standing
        try advance(&character, on: flowing, ticks: 1, jump: true)
        XCTAssertFalse(character.grounded)
        XCTAssertEqual(character.position, CellPosition(x: 10, y: 4), "the push stops at the step")
        XCTAssertEqual(character.liquidRemainderXQ8, 0)
    }

    func testNegativeChunkCoordinatesPush() throws {
        var cells: [CellPosition: Material] = [:]
        for x in -20...0 {
            cells[CellPosition(x: x, y: 0)] = .solid
        }
        for y in 1...63 {
            for x in -16 ... -8 {
                cells[CellPosition(x: x, y: y)] = .water
            }
        }
        let start = FixtureCharacter(position: CellPosition(x: -14, y: 20), grounded: false,
                                     verticalVelocity: 12, verticalRemainder: 0)
        XCTAssertEqual(SimulationGrid.locate(start.cameraCenter).0, ChunkPosition(x: -1, y: 0))
        let both = try snapshot(cells: cells, flows: [
            ChunkFlowVelocity(position: Self.originChunk, velocity: FlowVelocity(dx: Self.fullPush, dy: 0)),
            ChunkFlowVelocity(position: ChunkPosition(x: -1, y: 0), velocity: FlowVelocity(dx: -Self.fullPush, dy: 0)),
        ])
        var character = start
        try advance(&character, on: both, ticks: 3)
        XCTAssertEqual(character.position.x, -17, "chunk (-1, 0)'s leftward flow")

        let originOnly = try snapshot(cells: cells, flows: [
            ChunkFlowVelocity(position: Self.originChunk, velocity: FlowVelocity(dx: Self.fullPush, dy: 0)),
        ])
        character = start
        try advance(&character, on: originOnly, ticks: 3)
        XCTAssertEqual(character.position.x, -14, "chunk (0, 0)'s flow does not reach x < 0")
    }

    // MARK: - Vertical carry

    func testUpwardPushAddsQuarterCellsWithoutChangingVerticalVelocity() throws {
        let flowing = try liquidWorld(flow: FlowVelocity(dx: 0, dy: Self.fullPush))
        let still = try liquidWorld(flow: nil)
        var character = hop
        var twin = hop
        for tick in 1...10 {
            try character.advance(snapshot: flowing, horizontal: 0, jump: false)
            try twin.advance(snapshot: still, horizontal: 0, jump: false)
            XCTAssertEqual(qc(character) - qc(twin), 4 * tick, "tick \(tick)")
            XCTAssertEqual(character.verticalVelocity, twin.verticalVelocity, "tick \(tick)")
            XCTAssertEqual(character.liquidRemainderYQ8, 0, "tick \(tick)")
            XCTAssertEqual(character.position.x, 10, "tick \(tick)")
        }
    }

    func testVerticalCarryReleasesOneQuarterCellThroughTheQ8Divisor() throws {
        let still = try liquidWorld(flow: nil)
        for sign in [1, -1] {
            let world = try liquidWorld(flow: FlowVelocity(dx: 0, dy: Int16(sign * 12)))
            var character = hop
            var twin = hop
            for tick in 1...22 {
                try character.advance(snapshot: world, horizontal: 0, jump: false)
                try twin.advance(snapshot: still, horizontal: 0, jump: false)
                XCTAssertEqual(character.verticalVelocity, twin.verticalVelocity, "sign \(sign) tick \(tick)")
                if tick == 21 {
                    XCTAssertEqual(qc(character) - qc(twin), 0, "sign \(sign)")
                    XCTAssertEqual(character.liquidRemainderYQ8, sign * 63, "sign \(sign)")
                }
            }
            XCTAssertEqual(qc(character) - qc(twin), sign, "sign \(sign)")
            XCTAssertEqual(character.liquidRemainderYQ8, sign * 2, "sign \(sign)")
        }
    }

    /// The push moves where the counted fall starts (and lands sooner), but the
    /// landing speed stays the gravity speed.
    func testPushMovesFallStartButNotImpactVelocity() throws {
        let still = try liquidWorld(flow: nil)
        let down = try liquidWorld(flow: FlowVelocity(dx: 0, dy: -Self.fullPush))
        func fall(on world: SimulationSnapshot) throws -> (ticks: Int, character: FixtureCharacter,
                                                           velocities: [Int]) {
            var character = FixtureCharacter(position: CellPosition(x: 10, y: 50))
            var velocities: [Int] = []
            for tick in 1...40 {
                try character.advance(snapshot: world, horizontal: 0, jump: false)
                velocities.append(character.verticalVelocity)
                if character.landedThisTick { return (tick, character, velocities) }
            }
            XCTFail("no landing within 40 ticks")
            return (0, character, velocities)
        }
        let dry = try fall(on: still)
        let pushed = try fall(on: down)
        XCTAssertEqual(dry.ticks, 22)
        XCTAssertEqual(dry.character.position.y, 1)
        XCTAssertEqual(dry.character.lastLandingImpactVelocity, 12)
        XCTAssertEqual(dry.character.lastLandingFallDistance, 47)
        XCTAssertEqual(pushed.ticks, 17)
        XCTAssertEqual(pushed.character.position.y, 1)
        XCTAssertEqual(pushed.character.lastLandingImpactVelocity, 12)
        XCTAssertEqual(pushed.character.lastLandingFallDistance, 43)
        XCTAssertEqual(Array(pushed.velocities.prefix(16)), Array(dry.velocities.prefix(16)))
    }

    func testVerticalBlockResetsLiquidRemainderY() throws {
        // The ceiling lies on her head after the first tick, which lifts her to y 22.
        let ceilingY = 22 + FixtureCharacter.height
        var ceiling: [CellPosition: Material] = [:]
        for x in 8...16 {
            ceiling[CellPosition(x: x, y: ceilingY)] = .solid
        }
        let world = try liquidWorld(flow: FlowVelocity(dx: 0, dy: 12), overrides: ceiling)
        var character = hop
        try advance(&character, on: world, ticks: 1)
        XCTAssertEqual(character.position.y, 22)
        XCTAssertEqual(character.liquidRemainderYQ8, 3)
        try advance(&character, on: world, ticks: 1)
        XCTAssertEqual(character.position.y, 22, "the ceiling stops the rise")
        XCTAssertEqual(character.verticalVelocity, 0)
        XCTAssertEqual(character.liquidRemainderYQ8, 0)
    }

    // MARK: - Snapshot-only and determinism

    func testReadsOnlyTheSnapshotArgument() throws {
        let base = try liquidWorld(flow: nil)
        let right = withFlows(base, [ChunkFlowVelocity(position: Self.originChunk,
                                                       velocity: FlowVelocity(dx: 512, dy: 0))])
        let left = withFlows(base, [ChunkFlowVelocity(position: Self.originChunk,
                                                      velocity: FlowVelocity(dx: -512, dy: 0))])
        XCTAssertEqual(right.chunks.fullChunks, left.chunks.fullChunks)
        var towardRight = hop
        var towardLeft = hop
        try advance(&towardRight, on: right, ticks: 4)
        try advance(&towardLeft, on: left, ticks: 4)
        XCTAssertEqual(towardRight.position.x, 12)
        XCTAssertEqual(towardLeft.position.x, 8)

        let again = withFlows(try liquidWorld(flow: nil), right.chunkFlows)
        XCTAssertEqual(again, right)
        var first = hop
        var second = hop
        for tick in 1...22 {
            try first.advance(snapshot: right, horizontal: 0, jump: false)
            try second.advance(snapshot: again, horizontal: 0, jump: false)
            XCTAssertEqual(first, second, "tick \(tick)")
        }
    }

    func testRunTwiceIsIdentical() throws {
        func run() throws -> [FixtureCharacter] {
            let world = try liquidWorld(flow: FlowVelocity(dx: 300, dy: -77))
            var character = hop
            var trace: [FixtureCharacter] = []
            for _ in 0..<22 {
                try character.advance(snapshot: world, horizontal: 0, jump: false)
                trace.append(character)
            }
            return trace
        }
        let first = try run()
        XCTAssertEqual(first, try run())
        XCTAssertGreaterThan(first.last!.position.x, 10, "the current moved the character")
    }

    /// A shaft with a water source row at the top and a drain row at the bottom
    /// carries a steady downward stream; a character hopping inside it gets
    /// the same push from every worker count.
    func testPhasedWorkerCountsAgree() throws {
        func run(_ schedule: SimulationSchedule) throws -> (pushed: [FixtureCharacter], unpushed: FixtureCharacter) {
            var simulation = Simulation(seed: 42, schedule: schedule)
            var cells: [CellPosition: Material] = [:]
            for y in 0...40 {
                cells[CellPosition(x: 7, y: y)] = .solid
                cells[CellPosition(x: 17, y: y)] = .solid
            }
            for x in 8...16 {
                cells[CellPosition(x: x, y: 0)] = .solid
                for y in 2...31 {
                    cells[CellPosition(x: x, y: y)] = .water
                }
            }
            for position in cells.keys.sorted(by: { ($0.y, $0.x) < ($1.y, $1.x) }) {
                try simulation.enqueue(SimulationCommand(tick: 1, position: position, material: cells[position]!))
            }
            var character = standing
            var unpushed = standing
            var trace: [FixtureCharacter] = []
            for _ in 0..<120 {
                let next = simulation.currentTick + 1
                for x in 8...16 {
                    try simulation.enqueue(SimulationCommand(tick: next, position: CellPosition(x: x, y: 31),
                                                             material: .water))
                    try simulation.enqueue(SimulationCommand(tick: next, position: CellPosition(x: x, y: 1),
                                                             material: .empty))
                }
                try simulation.advance()
                try character.advance(snapshot: simulation.snapshot, horizontal: 0, jump: true)
                try unpushed.advance(snapshot: withFlows(simulation.snapshot, []), horizontal: 0, jump: true)
                trace.append(character)
            }
            return (trace, unpushed)
        }
        let single = try run(.singleWorker)
        XCTAssertNotEqual(single.pushed.last, single.unpushed, "the stream pushed the character")
        for workers in [2, 4] {
            let phased = try run(.phased(workers: workers))
            XCTAssertEqual(phased.pushed, single.pushed, "phased(workers: \(workers))")
            XCTAssertNotEqual(phased.pushed.last, phased.unpushed, "phased(workers: \(workers)) pushed")
        }
    }

    func testCaveRunPushAppliesWhileStunned() throws {
        func run(wet: Bool) throws -> CaveRun {
            var cells: [CellPosition: Material] = [:]
            for x in 0..<64 {
                cells[CellPosition(x: x, y: 8)] = .solid
            }
            if wet {
                for y in 30...62 {
                    for x in 20...43 {
                        cells[CellPosition(x: x, y: y)] = .water
                    }
                }
            }
            var run = try CaveRun.authored(seed: 7, width: 64, height: 64, cells: cells,
                                           playerPosition: CellPosition(x: 30, y: 40))
            XCTAssertTrue(run.applyPlayerStatus(StatusEffect(status: .stunned, remainingTicks: 600, source: .spell,
                                                             potency: 0)))
            for tick in 1...8 {
                XCTAssertTrue(run.playerMovementBlocked, "wet \(wet) tick \(tick)")
                try run.advance(horizontal: 1, jump: true, heldJump: true)
                XCTAssertFalse(run.character.grounded, "wet \(wet) tick \(tick)")
            }
            return run
        }
        let dry = try run(wet: false).character
        let wet = try run(wet: true).character
        XCTAssertEqual(dry.position.x, 30, "the stun dropped the input")
        XCTAssertEqual(wet.verticalVelocity, dry.verticalVelocity)
        XCTAssertTrue(wet.position != dry.position || wet.verticalRemainder != dry.verticalRemainder,
                      "the current moved the stunned character")
    }

    // MARK: - Saves

    func testRestoringInitStartsWithZeroRemainders() throws {
        let world = try liquidWorld(flow: FlowVelocity(dx: 64, dy: 12))
        var live = hop
        try advance(&live, on: world, ticks: 5)
        XCTAssertEqual(live.liquidRemainderXQ8, 80)
        XCTAssertEqual(live.liquidRemainderYQ8, 15)
        let restored = FixtureCharacter(position: live.position, grounded: live.grounded,
                                        verticalVelocity: live.verticalVelocity,
                                        verticalRemainder: live.verticalRemainder,
                                        lastLandingImpactVelocity: live.lastLandingImpactVelocity,
                                        levitationEnergy: live.levitationEnergy, fallStartY: live.fallStartY,
                                        landedThisTick: live.landedThisTick,
                                        lastLandingFallDistance: live.lastLandingFallDistance)
        XCTAssertEqual(restored.liquidRemainderXQ8, 0)
        XCTAssertEqual(restored.liquidRemainderYQ8, 0)
        XCTAssertNotEqual(restored, live)
        var cleared = live
        cleared.clearLiquidRemainders()
        XCTAssertEqual(restored, cleared, "the carry is the only difference")
        for fresh in [FixtureCharacter(), FixtureCharacter(position: CellPosition(x: 3, y: 4))] {
            XCTAssertEqual(fresh.liquidRemainderXQ8, 0)
            XCTAssertEqual(fresh.liquidRemainderYQ8, 0)
        }
    }

    func testStreamedSaveValidatesMidPush() throws {
        let world = try liquidWorld(flow: FlowVelocity(dx: 64, dy: 12))
        var character = hop
        try advance(&character, on: world, ticks: 5)
        XCTAssertNotEqual(character.liquidRemainderXQ8, 0)
        XCTAssertNotEqual(character.liquidRemainderYQ8, 0)
        XCTAssertNoThrow(try StreamedRunSaveLimits.validateCharacter(character))
        var tampered = character
        tampered.perkFireImmunity = true
        XCTAssertThrowsError(try StreamedRunSaveLimits.validateCharacter(tampered)) { error in
            XCTAssertEqual(error as? StreamedRunSaveError, .invalidCharacterField(.perks))
        }
    }
}
