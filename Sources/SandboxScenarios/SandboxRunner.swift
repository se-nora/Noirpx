import SimulationCore

/// Plays a validated Cave Run scenario one fixed tick at a time
/// (`StreamedSandboxRunner` plays a streamed one).
///
/// Per tick, in declaration order, the tick's actions apply: `move` sets the
/// held direction, `jump` presses jump this tick (buffered, see character.md),
/// `levitate` sets the held jump,
/// `paint` enqueues cells (y then x),
/// `paintedBlast` queues the paint tool's explosion-brush blast,
/// `cast` spawns a projectile while the run is playing, `castWand` starts the
/// loaded wand's cast sequence; both are skipped, with no throw, while the
/// player's statuses block attack (`CaveRun.playerAttackBlocked`: frozen). The
/// wand then ticks, and the casts it releases
/// spawn toward the latest `castWand` aim while the run is playing; an idle
/// wand releases none, so scenarios without `castWand` never touch it. Then
/// the cave run advances once over the whole world (no active-chunk
/// restriction). The
/// runner has no randomness of its own; the simulation RNG is the only source.
public struct SandboxRunner {
    /// Material of the one-cell ring on the world edge: indestructible, so
    /// paint, digging and explosions cannot open the world edge.
    public static let borderMaterial: Material = .sanctuaryWall

    public let scenario: SandboxScenario
    /// The scenario's Cave Run world.
    public let cave: SandboxCaveWorld
    /// Settable inside the module so tests can apply statuses between steps.
    public internal(set) var run: CaveRun
    /// Completed ticks, 0...scenario.durationTicks.
    public private(set) var tick: Int = 0
    private var heldMove: Int = 0
    private var heldJump = false
    private(set) var wandController: WandController
    private var wandAim: CellPosition?
    private let actionsByTick: [Int: [SandboxAction]]

    public var isFinished: Bool { tick >= scenario.durationTicks }

    /// - Throws: `SandboxError.wrongRunKind` for a streamed scenario, before
    ///   validation; then the first validation error.
    public init(scenario: SandboxScenario) throws {
        guard let cave = scenario.cave else {
            throw SandboxError.wrongRunKind(id: scenario.id, actual: scenario.runKind)
        }
        try scenario.validate()
        self.scenario = scenario
        self.cave = cave
        let width = cave.worldWidth
        let height = cave.worldHeight

        var cells: [CellPosition: Material] = [:]
        for shape in cave.layout.shapes {
            for cell in shape.rect.cells {
                cells[cell] = shape.material == .empty ? nil : shape.material
            }
        }
        if let arena = cave.layout.boss {
            let outer = arena.outerRect
            for y in outer.minY...outer.maxY {
                for x in outer.minX...outer.maxX {
                    let position = CellPosition(x: x, y: y)
                    let material = arena.material(at: position)
                    cells[position] = material == .empty ? nil : material
                }
            }
        }
        // Border ring; it wins over any authored shape.
        for x in 0..<width {
            cells[CellPosition(x: x, y: 0)] = Self.borderMaterial
            cells[CellPosition(x: x, y: height - 1)] = Self.borderMaterial
        }
        for y in 0..<height {
            cells[CellPosition(x: 0, y: y)] = Self.borderMaterial
            cells[CellPosition(x: width - 1, y: y)] = Self.borderMaterial
        }

        var run = try CaveRun.authored(seed: scenario.seed, width: width, height: height,
                                       cells: cells, playerPosition: cave.layout.player,
                                       biomeName: cave.biomeName)
        // One slot per spell; a spell-less layout still needs one (empty) slot.
        var slots: [Spell?] = []
        for id in cave.layout.spells {
            guard let blueprint = RecipeRegistry.blueprintById[id] else { throw SandboxError.spellNotCastable(id) }
            slots.append(Spell(blueprint: blueprint))
        }
        if slots.isEmpty { slots.append(nil) }
        run.wands = [Wand(slots: slots, capacity: slots.count)]
        if let arena = cave.layout.boss {
            try run.attachBoss(arena: arena)
        }
        for perk in cave.layout.perks {
            _ = run.selectPerk(perk)
        }
        // A pack label stands for the id of the first creature added with it,
        // which leads the pack.
        var packIdsByLabel: [UInt64: UInt64] = [:]
        for (index, creature) in cave.layout.creatures.enumerated() {
            let packId = creature.pack.flatMap { packIdsByLabel[$0] }
            guard let id = run.addCreature(kind: creature.kind, at: creature.position,
                                           direction: creature.direction, packId: packId) else {
                throw SandboxError.creatureOutsideWorld(index: index, position: creature.position)
            }
            if let label = creature.pack, packId == nil {
                run.makePackLeader(creatureId: id)
                packIdsByLabel[label] = id
            }
        }
        self.run = run
        wandController = WandController(wand: run.wands[0], manaPool: ManaPool(), seed: scenario.seed, wandIndex: 0)
        wandController.perkValues = run.wandPerkValues
        actionsByTick = scenario.actionsByTick
    }

    /// Applies this tick's scripted actions and advances one tick.
    /// - Throws: `SandboxError.alreadyFinished` past the time box;
    ///   `SandboxError.castFailed` when a cast spawns no projectile;
    ///   `SandboxError.wandCastFailed` when `castWand` cannot start the wand;
    ///   `SandboxError.paintedBlastRejected` when the run queues no blast.
    public mutating func step() throws {
        guard !isFinished else { throw SandboxError.alreadyFinished }
        var jump = false
        for action in actionsByTick[tick] ?? [] {
            switch action {
            case .move(let direction):
                heldMove = direction
            case .jump:
                jump = true
            case .levitate(let held):
                heldJump = held
            case .paint(let material, let rect):
                for cell in rect.cells {
                    try run.paint(material, at: cell)
                }
            case .paintedBlast(let center, let radius):
                guard try run.enqueuePaintedBlast(center: center, radius: radius) else {
                    throw SandboxError.paintedBlastRejected(tick: tick)
                }
            case .cast(let spell, let aim):
                if run.playerAttackBlocked { continue }
                guard run.outcome == .playing else { continue }
                guard let blueprint = RecipeRegistry.blueprintById[spell] else {
                    throw SandboxError.spellNotCastable(spell)
                }
                let id = run.castSpell(blueprint: blueprint, origin: run.character.cameraCenter, toward: aim)
                guard id != 0 else { throw SandboxError.castFailed(tick: tick, spell: spell) }
            case .castWand(let aim):
                if run.playerAttackBlocked { continue }
                wandAim = aim
                let result = wandController.tryStartCast()
                guard result == .started else { throw SandboxError.wandCastFailed(tick: tick, result: result) }
            }
        }
        let pending = wandController.tick()
        if run.outcome == .playing, let aim = wandAim {
            for cast in pending {
                let aimed = CellPosition(x: aim.x + cast.aimOffset.x, y: aim.y + cast.aimOffset.y)
                let id = run.castSpell(blueprint: cast.blueprint, origin: run.character.cameraCenter, toward: aimed)
                guard id != 0 else { throw SandboxError.castFailed(tick: tick, spell: cast.blueprint.id) }
            }
        }
        try run.advance(horizontal: heldMove, jump: jump, heldJump: heldJump, activeChunks: nil)
        tick += 1
    }
}
