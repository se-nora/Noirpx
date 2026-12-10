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
    /// `FixtureViewport` accepts at most `FixtureViewport.longEdgeCells` (509).
    public static let longEdgeRange = 16...509
}

extension SandboxScenario {
    /// Throws the first `SandboxError` found, checking fields in declaration
    /// order. Arithmetic is overflow-safe for any `Int` input.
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
        guard SandboxValidation.worldSizeRange.contains(worldWidth),
              SandboxValidation.worldSizeRange.contains(worldHeight) else {
            throw SandboxError.worldSizeOutOfRange(width: worldWidth, height: worldHeight)
        }
        try validateLayout()
        try validateInputs()
        guard contains(camera.center), SandboxValidation.longEdgeRange.contains(camera.longEdgeCells) else {
            throw SandboxError.invalidCamera
        }
    }

    private func validateLayout() throws {
        for (index, shape) in layout.shapes.enumerated() where !fits(shape.rect) {
            throw SandboxError.shapeOutsideWorld(index: index)
        }
        guard fits(layout.player, width: FixtureCharacter.width, height: FixtureCharacter.height) else {
            throw SandboxError.playerOutsideWorld(layout.player)
        }
        for (index, creature) in layout.creatures.enumerated() {
            let body = species(for: creature.kind)
            guard fits(creature.position, width: body.width, height: body.height) else {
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
    }

    /// True for a spell that flies (lifetime above 0); modifiers only change the next one.
    private static func flies(_ spell: String) -> Bool {
        (RecipeRegistry.blueprintById[spell]?.lifetimeTicks ?? 0) > 0
    }

    private func validateInputs() throws {
        var paintedCellsByTick: [Int: Int] = [:]
        for input in inputs {
            guard input.tick >= 0, input.tick < durationTicks else {
                throw SandboxError.inputOutsideTimeBox(tick: input.tick, durationTicks: durationTicks)
            }
            switch input.action {
            case .move(let value):
                guard (-1...1).contains(value) else { throw SandboxError.invalidMove(tick: input.tick, value: value) }
            case .jump, .levitate:
                break
            case .cast(let spell, let aim):
                guard contains(aim) else { throw SandboxError.aimOutsideWorld(tick: input.tick) }
                guard layout.spells.contains(spell) else {
                    throw SandboxError.castSpellNotInLoadout(tick: input.tick, spell: spell)
                }
                guard Self.flies(spell) else { throw SandboxError.spellNotCastable(spell) }
            case .castWand(let aim):
                guard contains(aim) else { throw SandboxError.aimOutsideWorld(tick: input.tick) }
            case .paint(_, let rect):
                guard fits(rect) else { throw SandboxError.paintOutsideWorld(tick: input.tick) }
                // A validated rect lies inside a world of at most 512x512 cells,
                // so the product and the per-tick sum cannot overflow.
                let cells = paintedCellsByTick[input.tick, default: 0] + rect.width * rect.height
                guard cells <= Simulation.maxSpellCommandsPerTick else {
                    throw SandboxError.paintBudgetExceeded(tick: input.tick, cells: cells)
                }
                paintedCellsByTick[input.tick] = cells
            case .paintedBlast(let center, let radius):
                guard contains(center) else { throw SandboxError.paintedBlastOutsideWorld(tick: input.tick) }
                guard (1...BrushShape.maxRadius).contains(radius) else {
                    throw SandboxError.invalidBlastRadius(tick: input.tick, radius: radius)
                }
            }
        }
    }

    private func contains(_ position: CellPosition) -> Bool {
        position.x >= 0 && position.x < worldWidth && position.y >= 0 && position.y < worldHeight
    }

    private func fits(_ rect: SandboxRect) -> Bool {
        rect.width >= 1 && rect.height >= 1
            && fits(CellPosition(x: rect.x, y: rect.y), width: rect.width, height: rect.height)
    }

    /// True when a `width` x `height` body at `origin` lies inside the world.
    /// `worldWidth - width` cannot overflow: the world side is 16...512 and
    /// `width` is at least 1.
    private func fits(_ origin: CellPosition, width: Int, height: Int) -> Bool {
        origin.x >= 0 && origin.y >= 0
            && origin.x <= worldWidth - width && origin.y <= worldHeight - height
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
