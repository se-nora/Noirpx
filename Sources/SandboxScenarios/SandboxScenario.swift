import SimulationCore

/// The kind of run a scenario plays: an authored Cave Run or the streamed world.
public enum SandboxRunKind: String, CaseIterable, Equatable, Sendable {
    case cave, streamed
}

/// A Cave Run scenario's world: an authored layout inside a fixed-size world,
/// framed by a fixed camera.
public struct SandboxCaveWorld: Equatable, Sendable {
    /// World size in cells; the world spans x 0..<worldWidth, y 0..<worldHeight.
    public let worldWidth: Int
    public let worldHeight: Int
    public let layout: SandboxLayout
    public let camera: SandboxCamera
    /// Biome whose background fills empty cells (`"surface"` = legacy colour).
    public let biomeName: String
    /// Temperature of the surroundings in °C, everywhere in the world.
    public let ambientCelsius: Int
}

/// A streamed-run scenario's world: the generated streamed world from `start`,
/// framed by a camera that follows the character.
public struct SandboxStreamedWorld: Equatable, Sendable {
    public let start: StreamedRun.Start
    /// Cells on the long edge of the follow camera's frame
    /// (`SandboxValidation.longEdgeRange`).
    public let cameraLongEdgeCells: Int
}

/// What a scenario runs in.
public enum SandboxWorld: Equatable, Sendable {
    case cave(SandboxCaveWorld)
    case streamed(SandboxStreamedWorld)
}

/// The ambient light a scenario's rendered video is composited with.
public enum SandboxVideoAmbient: Equatable, Sendable {
    /// Brighter than the game's, so unlit terrain stays readable.
    case bright
    /// The game's own, for a scenario that shows a light in the dark.
    case game
}

/// A time-boxed, deterministic showcase: a world, a scripted player, and a
/// camera framing, run for exactly `durationTicks` fixed ticks.
///
/// Scenarios are data. `SandboxRunner` plays a Cave Run scenario and
/// `StreamedSandboxRunner` a streamed one, one tick at a time; the headless
/// renderer and tests consume the runner's state. Validation is fail-closed
/// (`validate()`), and every field is checked before a run starts.
public struct SandboxScenario: Equatable, Sendable {
    /// Stable kebab-case id (`[a-z0-9]` segments joined by `-`, 1-48 characters).
    public let id: String
    /// Caption burned into rendered videos (single line, at most 48 characters).
    public let title: String
    /// One-line description of the interaction the scenario shows.
    public let summary: String
    /// Time box in fixed ticks (60 per second), 1...18000. Required by type:
    /// there is no default, and an out-of-range value is rejected, not clamped.
    public let durationTicks: Int
    /// One line naming the measured events that justify `durationTicks`.
    public let durationRationale: String
    /// Seed of the run (the simulation RNG of a Cave Run, the world generator
    /// of a streamed run): the only randomness in a run.
    public let seed: UInt64
    public let world: SandboxWorld
    /// Scripted inputs; ticks are 0-based and must lie inside the time box.
    public let inputs: [SandboxInput]
    /// Whether rendered videos add the player's current whole-number health to
    /// the caption.
    public let showsPlayerHealth: Bool
    public let videoAmbient: SandboxVideoAmbient
    /// `#fileID` of the declaring file (`SandboxScenarios/<Name>.swift`), used
    /// to find the scenarios a change added or modified.
    public let sourceFile: String

    /// A Cave Run scenario in an authored `worldWidth` x `worldHeight` world.
    public init(id: String, title: String, summary: String,
                durationTicks: Int, durationRationale: String,
                worldWidth: Int, worldHeight: Int, seed: UInt64,
                layout: SandboxLayout, inputs: [SandboxInput], camera: SandboxCamera,
                biomeName: String = CaveBiomeRoster.biomeName(forLevel: 1),
                ambientCelsius: Int = 20,
                showsPlayerHealth: Bool = false, videoAmbient: SandboxVideoAmbient = .bright,
                sourceFile: String = #fileID) {
        self.id = id
        self.title = title
        self.summary = summary
        self.durationTicks = durationTicks
        self.durationRationale = durationRationale
        self.seed = seed
        world = .cave(SandboxCaveWorld(worldWidth: worldWidth, worldHeight: worldHeight,
                                       layout: layout, camera: camera,
                                       biomeName: biomeName, ambientCelsius: ambientCelsius))
        self.inputs = inputs
        self.showsPlayerHealth = showsPlayerHealth
        self.videoAmbient = videoAmbient
        self.sourceFile = sourceFile
    }

    /// A streamed-run scenario: the streamed world of `seed` with the
    /// character at `start`, framed by a camera following the character with
    /// `cameraLongEdgeCells` cells on the long edge. Inputs are limited to
    /// `move`, `jump` and `levitate`.
    public init(id: String, title: String, summary: String,
                durationTicks: Int, durationRationale: String,
                seed: UInt64, start: StreamedRun.Start, cameraLongEdgeCells: Int,
                inputs: [SandboxInput], showsPlayerHealth: Bool = false,
                videoAmbient: SandboxVideoAmbient = .bright, sourceFile: String = #fileID) {
        self.id = id
        self.title = title
        self.summary = summary
        self.durationTicks = durationTicks
        self.durationRationale = durationRationale
        self.seed = seed
        world = .streamed(SandboxStreamedWorld(start: start, cameraLongEdgeCells: cameraLongEdgeCells))
        self.inputs = inputs
        self.showsPlayerHealth = showsPlayerHealth
        self.videoAmbient = videoAmbient
        self.sourceFile = sourceFile
    }

    public var runKind: SandboxRunKind {
        switch world {
        case .cave: return .cave
        case .streamed: return .streamed
        }
    }

    /// The Cave Run world, or nil for a streamed scenario.
    public var cave: SandboxCaveWorld? {
        guard case .cave(let cave) = world else { return nil }
        return cave
    }

    /// The streamed world, or nil for a Cave Run scenario.
    public var streamed: SandboxStreamedWorld? {
        guard case .streamed(let streamed) = world else { return nil }
        return streamed
    }

    /// The scripted actions grouped by tick, each tick's in declaration order.
    var actionsByTick: [Int: [SandboxAction]] {
        var actionsByTick: [Int: [SandboxAction]] = [:]
        for input in inputs {
            actionsByTick[input.tick, default: []].append(input.action)
        }
        return actionsByTick
    }
}

/// The world at tick 0: material shapes, the player, creatures, the wand, and
/// the run's perks.
/// The runner always adds a one-cell `SandboxRunner.borderMaterial` ring on the
/// world edge.
public struct SandboxLayout: Equatable, Sendable {
    /// Stamped in order; a later shape overwrites an earlier one, `.empty` clears.
    public let shapes: [SandboxShape]
    /// Bottom-left cell of the 7x16 player body.
    public let player: CellPosition
    /// Added in order after the world is stamped.
    public let creatures: [SandboxCreature]
    /// Blueprint ids loaded into the single wand, in slot order (at most 8).
    public let spells: [String]
    /// Empty for the plain wand with one slot per spell, else exactly a core, a
    /// grip and an emitter, assembled into the wand that takes the spells.
    public let wandParts: [WandPart]
    /// Perks the run starts with, selected in this order; none repeats.
    public let perks: [PerkType]
    /// A boss arena stamped over the shapes, with its boss waiting inside.
    public let boss: BossArena?

    public init(shapes: [SandboxShape], player: CellPosition,
                creatures: [SandboxCreature] = [], spells: [String] = [], wandParts: [WandPart] = [],
                perks: [PerkType] = [], boss: BossArena? = nil) {
        self.shapes = shapes
        self.player = player
        self.creatures = creatures
        self.spells = spells
        self.wandParts = wandParts
        self.perks = perks
        self.boss = boss
    }

    /// The wand a run of this layout starts with, before any perk: one slot per
    /// spell, or the wand assembled from `wandParts`, which takes those spells.
    /// Validation and the runner both build it here; `spells` holds at most
    /// `SandboxValidation.maxSpells` ids.
    /// - Throws: `SandboxError.spellNotCastable` for an unknown spell id;
    ///   `SandboxError.invalidWandParts` unless `wandParts` is empty, or a core,
    ///   a grip and an emitter in that order that `WandAssembly.plan` accepts.
    func startingWand(seed: UInt64) throws -> Wand {
        // One slot per spell; a spell-less layout still needs one (empty) slot.
        var slots: [Spell?] = []
        for id in spells {
            guard let blueprint = RecipeRegistry.blueprintById[id] else { throw SandboxError.spellNotCastable(id) }
            slots.append(Spell(blueprint: blueprint))
        }
        if slots.isEmpty { slots.append(nil) }
        let spellWand = Wand(slots: slots, capacity: slots.count)
        guard !wandParts.isEmpty else { return spellWand }
        guard wandParts.map(\.partType) == [.core, .grip, .emitter],
              case .success(let plan) = WandAssembly.plan(carried: wandParts,
                                                          coreId: wandParts[0].partId,
                                                          gripId: wandParts[1].partId,
                                                          emitterId: wandParts[2].partId,
                                                          currentWand: spellWand,
                                                          baseSeed: seed,
                                                          fasterManaRegen: false) else {
            throw SandboxError.invalidWandParts
        }
        return plan.wand
    }
}

/// Axis-aligned cell rectangle from bottom-left (`x`, `y`). Cells iterate y then x.
public struct SandboxRect: Equatable, Sendable {
    public let x: Int
    public let y: Int
    public let width: Int
    public let height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    /// Cells in y-then-x order. Only meaningful for a validated rect.
    public var cells: [CellPosition] {
        var result: [CellPosition] = []
        result.reserveCapacity(width * height)
        for cellY in y..<y + height {
            for cellX in x..<x + width {
                result.append(CellPosition(x: cellX, y: cellY))
            }
        }
        return result
    }
}

public struct SandboxShape: Equatable, Sendable {
    public let material: Material
    public let rect: SandboxRect

    public init(_ material: Material, _ rect: SandboxRect) {
        self.material = material
        self.rect = rect
    }
}

public struct SandboxCreature: Equatable, Sendable {
    public let kind: Creature.Kind
    /// Bottom-left cell of the creature body.
    public let position: CellPosition
    /// Initial facing: -1 left, +1 right.
    public let direction: Int
    /// Label of the pack this creature belongs to (1, 2, ...); creatures with
    /// the same label share one pack, nil leaves it alone.
    public let pack: UInt64?

    public init(kind: Creature.Kind, position: CellPosition, direction: Int, pack: UInt64? = nil) {
        self.kind = kind
        self.position = position
        self.direction = direction
        self.pack = pack
    }
}

/// Fixed camera framing: the center cell and the number of cells on the long
/// edge of the frame. The simulated region does not depend on the camera.
public struct SandboxCamera: Equatable, Sendable {
    public let center: CellPosition
    public let longEdgeCells: Int

    public init(center: CellPosition, longEdgeCells: Int) {
        self.center = center
        self.longEdgeCells = longEdgeCells
    }
}

/// One scripted action applied before the material tick at `tick` (0-based).
public struct SandboxInput: Equatable, Sendable {
    public let tick: Int
    public let action: SandboxAction

    public init(tick: Int, action: SandboxAction) {
        self.tick = tick
        self.action = action
    }

    /// `action` at `from`, `from + every`, ... up to and including `through`.
    public static func repeating(_ action: SandboxAction, from: Int, through: Int, every: Int) -> [SandboxInput] {
        precondition(every >= 1, "every must be at least 1")
        return stride(from: from, through: through, by: every).map { SandboxInput(tick: $0, action: action) }
    }
}

public enum SandboxAction: Equatable, Sendable {
    /// Held horizontal direction (-1, 0, 1) from this tick until the next move.
    case move(Int)
    /// Jump on this tick only.
    case jump
    /// Held jump (levitation) from this tick until the next `levitate`.
    case levitate(Bool)
    /// Cast a loaded spell from the player's body center toward `aim`.
    case cast(spell: String, aim: CellPosition)
    /// Starts the loaded wand's cast sequence; the wand fires its slots in
    /// order on this and later ticks toward the latest `castWand` aim.
    case castWand(aim: CellPosition)
    /// Paint `material` into every cell of the rect for the next material tick.
    case paint(Material, SandboxRect)
    /// One painted blast of the brush `radius` at `center` for the next
    /// material tick. A tick holds at most one.
    case paintedBlast(center: CellPosition, radius: Int)
}
