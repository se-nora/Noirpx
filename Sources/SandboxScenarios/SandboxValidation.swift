import SimulationCore

/// Limits a sandbox scenario must satisfy. Values outside are rejected with a
/// `SandboxError`, never clamped.
public enum SandboxValidation {
    /// 1 tick up to 5 minutes at the fixed 60 Hz tick.
    public static let durationRange = 1...18000
    public static let worldSizeRange = 16...512
    public static let maxIdLength = 48
    public static let maxTitleLength = 48
    public static let maxSpells = 8
    /// `FixtureViewport` accepts at most `FixtureViewport.longEdgeCells`.
    public static let longEdgeRange = 16...StreamedRun.viewEdgeCells
}

extension SandboxScenario {
    /// Throws the first `SandboxError` found, checking the common fields in
    /// declaration order, then the world's. Arithmetic is overflow-safe for
    /// any `Int` input.
    public func validate() throws {
        guard Self.isValidId(id) else { throw SandboxError.invalidId(id) }
        try Self.validateText(title, field: .title)
        let titleLength = title.count
        guard titleLength <= SandboxValidation.maxTitleLength else { throw SandboxError.titleTooLong(titleLength) }
        try Self.validateText(summary, field: .summary)
        guard SandboxValidation.durationRange.contains(durationTicks) else {
            throw SandboxError.durationOutOfRange(durationTicks)
        }
        try Self.validateText(durationRationale, field: .durationRationale)
        switch world {
        case .cave(let cave):
            try validateCave(cave)
        case .streamed(let streamed):
            try validateStreamed(streamed)
        }
    }

    private func validateCave(_ cave: SandboxCaveWorld) throws {
        guard SandboxValidation.worldSizeRange.contains(cave.worldWidth),
              SandboxValidation.worldSizeRange.contains(cave.worldHeight) else {
            throw SandboxError.worldSizeOutOfRange(width: cave.worldWidth, height: cave.worldHeight)
        }
        try Self.validateLayout(cave, seed: seed)
        try validateCaveInputs(cave)
        guard cave.contains(cave.camera.center), SandboxValidation.longEdgeRange.contains(cave.camera.longEdgeCells) else {
            throw SandboxError.invalidCamera
        }
    }

    private static func validateLayout(_ cave: SandboxCaveWorld, seed: UInt64) throws {
        let layout = cave.layout
        for (index, shape) in layout.shapes.enumerated() where !cave.fits(shape.rect) {
            throw SandboxError.shapeOutsideWorld(index: index)
        }
        guard cave.fits(layout.player, width: FixtureCharacter.width, height: FixtureCharacter.height) else {
            throw SandboxError.playerOutsideWorld(layout.player)
        }
        for (index, creature) in layout.creatures.enumerated() {
            let body = species(for: creature.kind)
            guard cave.fits(creature.position, width: body.width, height: body.height) else {
                throw SandboxError.creatureOutsideWorld(index: index, position: creature.position)
            }
            guard creature.direction == -1 || creature.direction == 1 else {
                throw SandboxError.invalidDirection(creature.direction)
            }
        }
        guard layout.spells.count <= SandboxValidation.maxSpells else {
            throw SandboxError.tooManySpells(layout.spells.count)
        }
        for spell in layout.spells {
            guard let blueprint = RecipeRegistry.blueprintById[spell],
                  blueprint.lifetimeTicks > 0 || blueprint.flags.contains(.isModifier) else {
                throw SandboxError.spellNotCastable(spell)
            }
        }
        // A modifier alone releases nothing: the loadout needs a spell that flies.
        if let first = layout.spells.first, !layout.spells.contains(where: Self.flies) {
            throw SandboxError.spellNotCastable(first)
        }
        _ = try layout.startingWand(seed: seed)
        var perks: Set<PerkType> = []
        for perk in layout.perks where !perks.insert(perk).inserted {
            throw SandboxError.duplicatePerk(perk)
        }
        if let arena = layout.boss,
           !CaveRun.canAttachBoss(arena: arena, width: cave.worldWidth, height: cave.worldHeight) {
            throw SandboxError.invalidBossArena(originX: arena.originX, originY: arena.originY)
        }
    }

    /// True for a spell that flies (lifetime above 0); modifiers only change the next one.
    private static func flies(_ spell: String) -> Bool {
        (RecipeRegistry.blueprintById[spell]?.lifetimeTicks ?? 0) > 0
    }

    private func validateCaveInputs(_ cave: SandboxCaveWorld) throws {
        var paintedCellsByTick: [Int: Int] = [:]
        for input in inputs {
            try validateTick(input)
            switch input.action {
            case .move(let value):
                guard (-1...1).contains(value) else { throw SandboxError.invalidMove(tick: input.tick, value: value) }
            case .jump, .levitate:
                break
            case .cast(let spell, let aim):
                guard cave.contains(aim) else { throw SandboxError.aimOutsideWorld(tick: input.tick) }
                guard cave.layout.spells.contains(spell) else {
                    throw SandboxError.castSpellNotInLoadout(tick: input.tick, spell: spell)
                }
                guard Self.flies(spell) else { throw SandboxError.spellNotCastable(spell) }
            case .castWand(let aim):
                guard cave.contains(aim) else { throw SandboxError.aimOutsideWorld(tick: input.tick) }
            case .paint(_, let rect):
                guard cave.fits(rect) else { throw SandboxError.paintOutsideWorld(tick: input.tick) }
                // A validated rect lies inside a world of at most 512x512 cells,
                // so the product and the per-tick sum cannot overflow.
                let cells = paintedCellsByTick[input.tick, default: 0] + rect.width * rect.height
                guard cells <= Simulation.maxSpellCommandsPerTick else {
                    throw SandboxError.paintBudgetExceeded(tick: input.tick, cells: cells)
                }
                paintedCellsByTick[input.tick] = cells
            case .paintedBlast(let center, let radius):
                guard cave.contains(center) else { throw SandboxError.paintedBlastOutsideWorld(tick: input.tick) }
                guard (1...BrushShape.maxRadius).contains(radius) else {
                    throw SandboxError.invalidBlastRadius(tick: input.tick, radius: radius)
                }
            }
        }
    }

    /// The start (checked against the generator of `seed`), the inputs (only
    /// `move`, `jump`, `levitate` and `cast` of a spell that flies, aimed
    /// inside the streamed world), then the follow camera.
    private func validateStreamed(_ streamed: SandboxStreamedWorld) throws {
        do {
            _ = try StreamedRun.startPosition(streamed.start, generator: StreamedWorldGenerator(seed: seed))
        } catch StreamedRunError.invalidStart(let start) {
            throw SandboxError.invalidStreamedStart(start)
        }
        for input in inputs {
            try validateTick(input)
            switch input.action {
            case .move(let value):
                guard (-1...1).contains(value) else { throw SandboxError.invalidMove(tick: input.tick, value: value) }
            case .jump, .levitate:
                break
            case .cast(let spell, let aim):
                guard StreamedWorld.worldCells.contains(aim) else { throw SandboxError.aimOutsideWorld(tick: input.tick) }
                guard Self.flies(spell) else { throw SandboxError.spellNotCastable(spell) }
            case .castWand, .paint, .paintedBlast:
                throw SandboxError.actionNotSupportedInStreamedRun(tick: input.tick)
            }
        }
        guard SandboxValidation.longEdgeRange.contains(streamed.cameraLongEdgeCells) else {
            throw SandboxError.invalidCamera
        }
    }

    private func validateTick(_ input: SandboxInput) throws {
        guard input.tick >= 0, input.tick < durationTicks else {
            throw SandboxError.inputOutsideTimeBox(tick: input.tick, durationTicks: durationTicks)
        }
    }

    private static func validateText(_ text: String, field: SandboxError.Field) throws {
        guard !text.allSatisfy({ $0 == " " }) else { throw SandboxError.emptyText(field) }
        guard !text.unicodeScalars.contains(where: { $0 == "\t" || $0 == "\n" || $0 == "\r" }) else {
            throw SandboxError.textNotSingleLine(field)
        }
    }

    /// Kebab case: one or more `[a-z0-9]` segments joined by single `-`.
    static func isValidId(_ id: String) -> Bool {
        let scalars = Array(id.unicodeScalars)
        guard (1...SandboxValidation.maxIdLength).contains(scalars.count),
              scalars.first != "-", scalars.last != "-" else { return false }
        var previous: Unicode.Scalar? = nil
        for scalar in scalars {
            let isSegment = ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar)
            guard isSegment || (scalar == "-" && previous != "-") else { return false }
            previous = scalar
        }
        return true
    }
}

extension SandboxCaveWorld {
    fileprivate func contains(_ position: CellPosition) -> Bool {
        position.x >= 0 && position.x < worldWidth && position.y >= 0 && position.y < worldHeight
    }

    fileprivate func fits(_ rect: SandboxRect) -> Bool {
        rect.width >= 1 && rect.height >= 1
            && fits(CellPosition(x: rect.x, y: rect.y), width: rect.width, height: rect.height)
    }

    /// True when a `width` x `height` body at `origin` lies inside the world.
    /// `worldWidth - width` cannot overflow: the world side is 16...512 and
    /// `width` is at least 1.
    fileprivate func fits(_ origin: CellPosition, width: Int, height: Int) -> Bool {
        origin.x >= 0 && origin.y >= 0
            && origin.x <= worldWidth - width && origin.y <= worldHeight - height
    }
}
