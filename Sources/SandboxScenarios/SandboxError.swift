import SimulationCore

/// Why a sandbox scenario was rejected or could not continue. Validation
/// stops at the first failure, in the field order of `SandboxScenario`.
public enum SandboxError: Error, Equatable, Sendable, CustomStringConvertible {
    public enum Field: String, Equatable, Sendable {
        case title, summary, durationRationale
    }

    case invalidId(String)
    case duplicateId(String)
    case emptyText(Field)
    case textNotSingleLine(Field)
    case titleTooLong(Int)
    case durationOutOfRange(Int)
    case worldSizeOutOfRange(width: Int, height: Int)
    case shapeOutsideWorld(index: Int)
    case playerOutsideWorld(CellPosition)
    case creatureOutsideWorld(index: Int, position: CellPosition)
    case invalidDirection(Int)
    case invalidBossArena(originX: Int, originY: Int)
    case tooManySpells(Int)
    case spellNotCastable(String)
    case invalidWandParts
    case duplicatePerk(PerkType)
    case inputOutsideTimeBox(tick: Int, durationTicks: Int)
    case invalidMove(tick: Int, value: Int)
    case paintOutsideWorld(tick: Int)
    case aimOutsideWorld(tick: Int)
    case castSpellNotInLoadout(tick: Int, spell: String)
    case paintBudgetExceeded(tick: Int, cells: Int)
    case paintedBlastOutsideWorld(tick: Int)
    case invalidBlastRadius(tick: Int, radius: Int)
    case paintedBlastRejected(tick: Int)
    case invalidCamera
    case invalidStreamedStart(StreamedRun.Start)
    case actionNotSupportedInStreamedRun(tick: Int)
    case wrongRunKind(id: String, actual: SandboxRunKind)
    case castFailed(tick: Int, spell: String)
    case wandCastFailed(tick: Int, result: CastStartResult)
    case alreadyFinished

    public var description: String {
        switch self {
        case .invalidId(let id):
            return "invalid id \"\(id)\": use 1-48 characters of [a-z0-9] segments joined by -"
        case .duplicateId(let id):
            return "duplicate id \"\(id)\""
        case .emptyText(let field):
            return "\(field.rawValue) is empty"
        case .textNotSingleLine(let field):
            return "\(field.rawValue) contains a tab or line break"
        case .titleTooLong(let count):
            return "title has \(count) characters; at most \(SandboxValidation.maxTitleLength) fit the caption"
        case .durationOutOfRange(let ticks):
            return "durationTicks \(ticks) is outside \(SandboxValidation.durationRange)"
        case .worldSizeOutOfRange(let width, let height):
            return "world size \(width)x\(height) is outside \(SandboxValidation.worldSizeRange) per side"
        case .shapeOutsideWorld(let index):
            return "shape \(index) is empty or extends outside the world"
        case .playerOutsideWorld(let position):
            return "player body at (\(position.x), \(position.y)) extends outside the world"
        case .creatureOutsideWorld(let index, let position):
            return "creature \(index) at (\(position.x), \(position.y)) extends outside the world"
        case .invalidDirection(let direction):
            return "creature direction \(direction) is not -1 or 1"
        case .invalidBossArena(let originX, let originY):
            return "boss arena at (\(originX), \(originY)) does not fit the world with its exit on the exit band"
        case .tooManySpells(let count):
            return "\(count) spells exceed the wand capacity of \(SandboxValidation.maxSpells)"
        case .spellNotCastable(let spell):
            return "spell \"\(spell)\" is not a castable blueprint"
        case .invalidWandParts:
            return "wand parts must be empty, or a core, a grip and an emitter in that order "
                + "that assemble into a wand holding the layout's spells"
        case .duplicatePerk(let perk):
            return "duplicate perk \"\(perk.description)\""
        case .inputOutsideTimeBox(let tick, let durationTicks):
            return "input at tick \(tick) is outside the time box 0..<\(durationTicks)"
        case .invalidMove(let tick, let value):
            return "move \(value) at tick \(tick) is not -1, 0, or 1"
        case .paintOutsideWorld(let tick):
            return "paint at tick \(tick) is empty or extends outside the world"
        case .aimOutsideWorld(let tick):
            return "cast aim at tick \(tick) is outside the world"
        case .castSpellNotInLoadout(let tick, let spell):
            return "cast at tick \(tick) uses \"\(spell)\", which is not in the layout's spells"
        case .paintBudgetExceeded(let tick, let cells):
            return "tick \(tick) paints \(cells) cells; at most \(Simulation.maxSpellCommandsPerTick) apply per tick"
        case .paintedBlastOutsideWorld(let tick):
            return "painted blast at tick \(tick) is centred outside the world"
        case .invalidBlastRadius(let tick, let radius):
            return "painted blast radius \(radius) at tick \(tick) is outside 1...\(BrushShape.maxRadius)"
        case .paintedBlastRejected(let tick):
            return "painted blast at tick \(tick) was not queued: the run is over or the tick already has one"
        case .invalidCamera:
            return "camera center is outside the world or longEdgeCells is outside \(SandboxValidation.longEdgeRange)"
        case .invalidStreamedStart(let start):
            return "streamed start \(start) is outside its range: corridor depth \(StreamedRun.corridorStartDepths), "
                + "gallery band 0..<\(StreamedWorldGenerator.bandCount)"
        case .actionNotSupportedInStreamedRun(let tick):
            return "input at tick \(tick) is not move, jump, levitate or cast, the only actions of a streamed run"
        case .wrongRunKind(let id, let actual):
            return "scenario \"\(id)\" is a \(actual.rawValue) run, which this runner does not play"
        case .castFailed(let tick, let spell):
            return "cast of \"\(spell)\" at tick \(tick) spawned no projectile"
        case .wandCastFailed(let tick, let result):
            return "wand cast at tick \(tick) did not start: \(result)"
        case .alreadyFinished:
            return "scenario already ran for its whole time box"
        }
    }
}
