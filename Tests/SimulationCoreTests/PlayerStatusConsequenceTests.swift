/// What the player's statuses do: frozen and stunned block movement (frozen also
/// attacks) through the table creatures use, and water makes the player wet.
import WorldTestSupport
import XCTest
@testable import SimBenchmark
@testable import SimulationCore

final class PlayerStatusConsequenceTests: XCTestCase {
    /// Player position in the authored worlds; the body is x 20...26, y 10...25,
    /// standing on the floor at y 9, above the exit band so the level never completes.
    private let spawn = CellPosition(x: 20, y: 10)

    /// A body cell: the middle column, a few rows up.
    private var bodyCell: CellPosition { CellPosition(x: spawn.x + FixtureCharacter.width / 2, y: spawn.y + 1) }

    /// Where a thrown flask lands, far from the body.
    private let impact = CellPosition(x: 50, y: 30)

    /// A world with an indestructible floor (y 0...9) plus `cells`, which win over the floor.
    private func makeRun(_ cells: [CellPosition: Material] = [:],
                         player: CellPosition? = nil) throws -> CaveRun {
        var all: [CellPosition: Material] = [:]
        for x in 0..<64 {
            for y in 0...9 { all[CellPosition(x: x, y: y)] = .sanctuaryWall }
        }
        all.merge(cells) { _, new in new }
        return try CaveRun.authored(seed: 7, width: 64, height: 96, cells: all, playerPosition: player ?? spawn)
    }

    /// A walled shaft filled with water around the player.
    private func makeWaterTank() throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for y in spawn.y...35 {
            cells[CellPosition(x: 17, y: y)] = .sanctuaryWall
            cells[CellPosition(x: 29, y: y)] = .sanctuaryWall
            for x in 18...28 { cells[CellPosition(x: x, y: y)] = .water }
        }
        return try makeRun(cells)
    }

    /// Walls hugging a body full of blood, with `materials` at body cells.
    private func makeSlot(_ materials: [CellPosition: Material]) throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for y in spawn.y..<(spawn.y + FixtureCharacter.height) {
            cells[CellPosition(x: spawn.x - 1, y: y)] = .sanctuaryWall
            cells[CellPosition(x: spawn.x + FixtureCharacter.width, y: y)] = .sanctuaryWall
            for x in spawn.x..<(spawn.x + FixtureCharacter.width) {
                cells[CellPosition(x: x, y: y)] = .blood
            }
        }
        cells.merge(materials) { _, new in new }
        return try makeRun(cells)
    }

    private func effect(_ status: CreatureStatus, _ ticks: Int, _ potency: Int, _ source: StatusSource) -> StatusEffect {
        StatusEffect(status: status, remainingTicks: ticks, source: source, potency: potency)
    }

    private func advance(_ run: inout CaveRun, horizontal: Int = 0, jump: Bool = false,
                         heldJump: Bool = false, ticks: Int = 1) throws {
        for _ in 0..<ticks {
            try run.advance(horizontal: horizontal, jump: jump, heldJump: heldJump)
        }
    }

    private func iceUnderBody() -> [CellPosition: Material] {
        var cells: [CellPosition: Material] = [:]
        for x in 18...30 { cells[CellPosition(x: x, y: spawn.y - 1)] = .ice }
        return cells
    }

    private func expectedBlocks(_ status: CreatureStatus) -> (movement: Bool, attack: Bool) {
        switch status {
        case .frozen: return (true, true)
        case .stunned: return (true, false)
        case .burning, .wet, .poisoned, .electrified, .berserk: return (false, false)
        }
    }

    // MARK: - The blocking table

    func testBlocksTableIsExhaustiveAndMatchesRule() {
        XCTAssertFalse(StatusSlots().movementBlocked)
        XCTAssertFalse(StatusSlots().attackBlocked)
        var all = StatusSlots()
        for status in CreatureStatus.allCases {
            let expected = expectedBlocks(status)
            XCTAssertEqual(StatusSlots.blocks(status).movement, expected.movement, "\(status)")
            XCTAssertEqual(StatusSlots.blocks(status).attack, expected.attack, "\(status)")
            var alone = StatusSlots()
            alone.apply(effect(status, 10, 0, .spell))
            XCTAssertEqual(alone.movementBlocked, expected.movement, "\(status) alone")
            XCTAssertEqual(alone.attackBlocked, expected.attack, "\(status) alone")
            all.apply(effect(status, 10, 0, .spell))
        }
        XCTAssertTrue(all.movementBlocked)
        XCTAssertTrue(all.attackBlocked)
    }

    // MARK: - Frozen and stunned

    func testFrozenPlayerIgnoresMoveJumpAndFlaskForExactlyDTicks() throws {
        var run = try makeRun()
        XCTAssertEqual(run.flask.collect(material: .water, cells: 4), 4)
        try advance(&run, ticks: 3)
        let start = run.character.position
        XCTAssertTrue(run.applyPlayerStatus(effect(.frozen, 5, 0, .spell)))

        for call in 1...5 {
            XCTAssertTrue(run.playerAttackBlocked, "before call \(call)")
            XCTAssertTrue(run.playerMovementBlocked, "before call \(call)")
            XCTAssertFalse(run.throwFlask(at: impact), "before call \(call)")
            XCTAssertEqual(run.flask.totalCells, 4, "before call \(call)")
            try advance(&run, horizontal: 1, jump: true, heldJump: true)
            XCTAssertEqual(run.character.position, start, "call \(call)")
        }

        XCTAssertFalse(run.playerAttackBlocked)
        try advance(&run, horizontal: 1)
        XCTAssertGreaterThan(run.character.position.x, start.x, "call 6")
        XCTAssertTrue(run.throwFlask(at: impact))
        XCTAssertTrue(run.flask.isEmpty)
    }

    func testIceFreezeBlocks119Calls() throws {
        var run = try makeRun(iceUnderBody())
        XCTAssertTrue(run.applyPlayerStatus(effect(.wet, 1, 0, .materialWater)))

        // Tick T: the wet player on ice is frozen for 120, wet runs out in the
        // same countdown, so frozen reads 119 and is not applied again.
        try advance(&run, horizontal: 1)
        XCTAssertEqual(run.playerStatuses[.frozen], effect(.frozen, 119, 0, .materialIce))
        XCTAssertNil(run.playerStatuses[.wet])
        let frozenAt = run.character.position

        for call in 1...119 {
            try advance(&run, horizontal: 1)
            XCTAssertEqual(run.character.position, frozenAt, "call T+\(call)")
        }
        XCTAssertNil(run.playerStatuses[.frozen])

        try advance(&run, horizontal: 1)
        XCTAssertGreaterThan(run.character.position.x, frozenAt.x, "call T+120")
    }

    func testBlastStunBlocks59Calls() throws {
        var run = try makeRun()
        run.character.perkFireImmunity = true
        XCTAssertTrue(try run.enqueuePaintedBlast(center: bodyCell, radius: 3))

        try advance(&run, horizontal: 1)
        XCTAssertEqual(run.playerStatuses[.stunned], effect(.stunned, 59, 0, .explosion))
        let stunnedAt = run.character.position

        for call in 1...59 {
            try advance(&run, horizontal: 1)
            XCTAssertEqual(run.character.position, stunnedAt, "call T+\(call)")
        }
        XCTAssertNil(run.playerStatuses[.stunned])

        try advance(&run, horizontal: 1)
        XCTAssertGreaterThan(run.character.position.x, stunnedAt.x, "call T+60")
    }

    func testStunnedPlayerCannotWalkButCanThrow() throws {
        var run = try makeRun()
        XCTAssertEqual(run.flask.collect(material: .water, cells: 4), 4)
        let start = run.character.position
        XCTAssertTrue(run.applyPlayerStatus(effect(.stunned, 5, 0, .explosion)))

        XCTAssertTrue(run.playerMovementBlocked)
        XCTAssertFalse(run.playerAttackBlocked)
        try advance(&run, horizontal: 1, jump: true, heldJump: true)

        XCTAssertEqual(run.character.position, start)
        XCTAssertTrue(run.throwFlask(at: impact))
        XCTAssertTrue(run.flask.isEmpty)
    }

    func testBlockedPlayerStillFallsAndTakesFallDamage() throws {
        let height = CellPosition(x: spawn.x, y: 60)
        let startEnergy = FixtureCharacter.maxLevitationEnergy

        var control = try makeRun(player: height)
        var landed = false
        for _ in 0..<400 where !landed {
            try advance(&control)
            landed = control.character.grounded
        }
        XCTAssertTrue(landed)
        XCTAssertLessThan(control.healthThousandths, 100_000, "the fall hurts")

        var frozen = try makeRun(player: height)
        XCTAssertTrue(frozen.applyPlayerStatus(effect(.frozen, 10_000, 0, .spell)))
        var lastY = frozen.character.position.y
        for tick in 1...400 {
            try advance(&frozen, horizontal: 1, jump: true, heldJump: true)
            XCTAssertEqual(frozen.character.position.x, spawn.x, "tick \(tick)")
            XCTAssertLessThanOrEqual(frozen.character.position.y, lastY, "tick \(tick)")
            XCTAssertGreaterThanOrEqual(frozen.character.levitationEnergy, startEnergy, "tick \(tick)")
            lastY = frozen.character.position.y
            if frozen.character.grounded { break }
        }

        XCTAssertTrue(frozen.character.grounded)
        XCTAssertLessThan(lastY, height.y)
        XCTAssertEqual(frozen.character.position.y, control.character.position.y)
        XCTAssertEqual(frozen.healthThousandths, control.healthThousandths)
    }

    // MARK: - Water

    func testBurningPlayerEnteringWaterIsWetNotBurning() throws {
        var run = try makeWaterTank()
        XCTAssertTrue(run.applyPlayerStatus(effect(.burning, 100, 5, .materialFire)))

        try advance(&run)

        XCTAssertTrue(CaveRun.bodyTouchesWater(origin: run.character.position) { run.simulation.materialForGameplay(at: $0) })
        XCTAssertNil(run.playerStatuses[.burning])
        XCTAssertEqual(run.playerStatuses[.wet], effect(.wet, 119, 0, .materialWater))
        XCTAssertEqual(run.healthThousandths, 100_000, "no burning damage after the water")
    }

    func testFireAndWaterInOneTickLeavesWetNotBurning() throws {
        var run = try makeSlot([
            CellPosition(x: spawn.x, y: spawn.y): .water,
            CellPosition(x: spawn.x + 4, y: spawn.y + 8): .fire,
        ])

        try advance(&run)

        let origin = run.character.position
        let fire = CaveRun.hazardCellCounts(origin: origin) { run.simulation.materialForGameplay(at: $0) }.fire
        XCTAssertGreaterThanOrEqual(fire, 1, "the fire is still in the body")
        XCTAssertTrue(CaveRun.bodyTouchesWater(origin: origin) { run.simulation.materialForGameplay(at: $0) })
        XCTAssertNil(run.playerStatuses[.burning])
        XCTAssertEqual(run.playerStatuses[.wet], effect(.wet, 119, 0, .materialWater))
    }

    func testWetPlayerTouchingFireStartsBurningAndStaysWet_existingCreatureRule() throws {
        var run = try makeRun()
        XCTAssertTrue(run.applyPlayerStatus(effect(.wet, 1000, 0, .spell)))
        try run.paint(.fire, at: bodyCell)

        try advance(&run)

        XCTAssertEqual(run.playerStatuses[.burning], effect(.burning, 179, 5, .materialFire))
        XCTAssertEqual(run.playerStatuses[.wet], effect(.wet, 999, 0, .spell))

        var creature = Creature(id: 1, kind: .crawler, position: .init(x: 0, y: 0))
        creature.statuses.apply(effect(.wet, 100, 0, .spell))
        _ = creature.applyDamage(1, type: .fire, source: .projectile, statusSource: .projectile)
        XCTAssertNotNil(creature.statuses[.burning])
        XCTAssertNotNil(creature.statuses[.wet])
    }

    func testFireImmunePlayerStillGetsWet() throws {
        var run = try makeWaterTank()
        run.character.perkFireImmunity = true
        XCTAssertTrue(run.applyPlayerStatus(effect(.burning, 100, 5, .spell)))

        try advance(&run)

        XCTAssertNil(run.playerStatuses[.burning])
        XCTAssertEqual(run.playerStatuses[.wet], effect(.wet, 119, 0, .materialWater))
    }

    func testBodyTouchesWaterBoundsAndEdges() {
        let origin = spawn
        let width = FixtureCharacter.width
        let height = FixtureCharacter.height
        for y in origin.y..<(origin.y + height) {
            for x in origin.x..<(origin.x + width) {
                let cell = CellPosition(x: x, y: y)
                XCTAssertTrue(CaveRun.bodyTouchesWater(origin: origin) { $0 == cell ? .water : .empty }, "\(cell)")
            }
        }
        let row: (Int) -> Bool = { y in
            CaveRun.bodyTouchesWater(origin: origin) { $0.y == y ? .water : .empty }
        }
        XCTAssertFalse(row(origin.y - 1), "the row under the body")
        XCTAssertFalse(row(origin.y + height), "the row over the body")
        let column: (Int) -> Bool = { x in
            CaveRun.bodyTouchesWater(origin: origin) { $0.x == x ? .water : .empty }
        }
        XCTAssertFalse(column(origin.x - 1))
        XCTAssertFalse(column(origin.x + width))

        let everywhere: (CellPosition) -> Material = { _ in .water }
        let low = Simulation.coordinateBounds.lowerBound
        let high = Simulation.coordinateBounds.upperBound
        XCTAssertTrue(CaveRun.bodyTouchesWater(origin: CellPosition(x: low - width + 1, y: 0), materialAt: everywhere))
        XCTAssertFalse(CaveRun.bodyTouchesWater(origin: CellPosition(x: low - width, y: 0), materialAt: everywhere))
        XCTAssertTrue(CaveRun.bodyTouchesWater(origin: CellPosition(x: high, y: 0), materialAt: everywhere))
        XCTAssertFalse(CaveRun.bodyTouchesWater(origin: CellPosition(x: high + 1, y: 0), materialAt: everywhere))
        XCTAssertTrue(CaveRun.bodyTouchesWater(origin: CellPosition(x: 0, y: low - height + 1), materialAt: everywhere))
        XCTAssertFalse(CaveRun.bodyTouchesWater(origin: CellPosition(x: 0, y: low - height), materialAt: everywhere))
        XCTAssertTrue(CaveRun.bodyTouchesWater(origin: CellPosition(x: 0, y: high), materialAt: everywhere))
        XCTAssertFalse(CaveRun.bodyTouchesWater(origin: CellPosition(x: 0, y: high + 1), materialAt: everywhere))
    }

    // MARK: - One rule for creatures and the player

    func testPlayerAndCreatureBlockFlagsMatchForSameSequence() throws {
        var creature = Creature(id: 1, kind: .crawler, position: .init(x: 0, y: 0))
        var run = try makeRun()
        let scan = Creature.MaterialScan(inWater: false, inIce: false)
        let sequence: [Int: StatusEffect] = [
            1: effect(.frozen, 3, 0, .spell),
            2: effect(.stunned, 4, 0, .explosion),
            6: effect(.frozen, 2, 0, .spell),
        ]
        var sawMovementOnly = false
        var sawBoth = false
        var sawNeither = false

        for tick in 1...12 {
            if let applied = sequence[tick] {
                creature.statuses.apply(applied)
                XCTAssertTrue(run.applyPlayerStatus(applied))
            }
            let result = creature.tickStatuses(materialScan: scan)
            try advance(&run)

            XCTAssertEqual(run.playerMovementBlocked, result.movementBlocked, "tick \(tick)")
            XCTAssertEqual(run.playerAttackBlocked, result.attackBlocked, "tick \(tick)")
            XCTAssertEqual(run.playerStatuses, creature.statuses, "tick \(tick)")
            sawBoth = sawBoth || (result.movementBlocked && result.attackBlocked)
            sawMovementOnly = sawMovementOnly || (result.movementBlocked && !result.attackBlocked)
            sawNeither = sawNeither || (!result.movementBlocked && !result.attackBlocked)
        }
        XCTAssertTrue(sawBoth)
        XCTAssertTrue(sawMovementOnly)
        XCTAssertTrue(sawNeither)
    }

    func testCreatureWaterStepUnchanged() {
        var creature = Creature(id: 1, kind: .crawler, position: .init(x: 0, y: 0))
        creature.statuses.apply(effect(.burning, 100, 5, .spell))
        let wet = Creature.MaterialScan(inWater: true, inIce: false)

        _ = creature.tickStatuses(materialScan: wet)

        XCTAssertNil(creature.statuses[.burning])
        XCTAssertEqual(creature.statuses[.wet], effect(.wet, 120, 0, .materialWater))
        _ = creature.tickStatuses(materialScan: wet)
        XCTAssertEqual(creature.statuses[.wet], effect(.wet, 120, 0, .materialWater))
        XCTAssertEqual(StatusSlots.waterWetTicks, 120)
    }

    // MARK: - Allocation

    /// A run on a hand-placed floor with a sealed basin of water over the body's
    /// two bottom rows.
    private func makeBasinRun() throws -> CaveRun {
        let seed: UInt64 = DailyWorld.seed
        let world = CaveWorldGenerator(seed: seed, width: 128, height: 64).generate()
        var simulation = Simulation(seed: seed)
        for x in -30...30 {
            try simulation.enqueue(.init(tick: 1, position: .init(x: x, y: -2), material: .solid))
        }
        for y in -1...8 {
            for x in [-3, 7] {
                try simulation.enqueue(.init(tick: 1, position: .init(x: x, y: y), material: .solid))
            }
        }
        for y in -1...0 {
            for x in -2...6 {
                try simulation.enqueue(.init(tick: 1, position: .init(x: x, y: y), material: .water))
            }
        }
        try simulation.advance()
        var run = CaveRun(
            seed: seed, size: CaveWorldSize(width: 128, height: 64),
            world: world, character: FixtureCharacter(position: .init(x: 0, y: -1)),
            outcome: .playing, simulation: simulation, fallLimit: -1_000
        )
        for _ in 0..<30 { try run.advance(horizontal: 0, jump: false) }
        return run
    }

    func testWaterContactStepDoesNotAllocate() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let run = try makeBasinRun()
        XCTAssertTrue(CaveRun.bodyTouchesWater(origin: run.character.position) { run.simulation.materialForGameplay(at: $0) })
        var slots = StatusSlots()

        // Counted code uses `while`, never `for`-in (see `CalibrationSink.fill`).
        let count = try meter.count {
            var step = 0
            while step < 600 {
                if CaveRun.bodyTouchesWater(origin: run.character.position,
                                            materialAt: { run.simulation.materialForGameplay(at: $0) }) {
                    slots.applyWaterContact()
                }
                _ = slots.movementBlocked
                _ = slots.attackBlocked
                step += 1
            }
        }

        XCTAssertEqual(count.callingThread, 0)
        XCTAssertNotNil(slots[.wet])
    }
}
