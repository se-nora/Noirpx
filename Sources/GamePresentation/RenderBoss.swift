import Foundation
import SimulationCore

/// Renderer-facing boss: the faceted body and the marks of its current attack.
/// Drawn after creatures and before pickups, at its published position: unlike
/// creatures it is not interpolated between ticks.
public struct RenderBoss: Equatable, Sendable {
    /// The attack being announced or carried out.
    public struct Attack: Equatable, Sendable {
        public let kind: BossEncounter.AttackKind
        /// False during the windup, which only announces the attack.
        public let isStriking: Bool
        /// Ticks until the windup or strike ends; moves the marks' pattern.
        public let ticksRemaining: Int
        /// The areas the attack covers.
        public let areas: [CellRect]
    }

    /// World position (lower-left cell of the body).
    public let position: CellPosition
    /// 1 to 3; selects the body's colour.
    public let phase: Int
    public let hitFlashTicks: Int
    /// Nil while the boss is dormant or recovering.
    public let attack: Attack?

    /// Nil once the boss is defeated: nothing of it is drawn any more.
    public init?(_ boss: BossEncounter) {
        guard boss.status != .defeated else { return nil }
        self.position = boss.position
        self.phase = boss.phase
        self.hitFlashTicks = boss.hitFlashTicksRemaining
        let areas = boss.dangerRects.map { CellRect(minX: $0.minX, minY: $0.minY, maxX: $0.maxX, maxY: $0.maxY) }
        switch boss.stage {
        case .windup(let kind) where !areas.isEmpty:
            self.attack = Attack(kind: kind, isStriking: false, ticksRemaining: boss.stageTicksRemaining, areas: areas)
        case .strike(let kind) where !areas.isEmpty:
            self.attack = Attack(kind: kind, isStriking: true, ticksRemaining: boss.stageTicksRemaining, areas: areas)
        case .recover, .windup, .strike:
            self.attack = nil
        }
    }

    // MARK: - Colours (0xAABBGGRR, like `FixturePixels.materialColor`)

    /// Body colour of a phase's middle facets: teal, then amber, then crimson.
    public static func bodyColor(phase: Int) -> UInt32 {
        switch phase {
        case 1: return 0xffb4a028   // RGB (40, 160, 180)
        case 2: return 0xff2896dc   // RGB (220, 150, 40)
        default: return 0xff4632d2  // RGB (210, 50, 70)
        }
    }

    /// Mark colour of an attack, in its windup and its strike.
    public static func attackColor(_ kind: BossEncounter.AttackKind) -> UInt32 {
        switch kind {
        case .shardBurst: return 0xffb060ff     // RGB (255, 96, 176)
        case .prismBeam: return 0xfffff080      // RGB (128, 240, 255)
        case .floorEruption: return 0xff2896ff  // RGB (255, 150, 40)
        case .summon: return 0xff5affaa         // RGB (170, 255, 90)
        }
    }

    private static let outlineColor: UInt32 = 0xff2a1a1c
    private static let coreColor: UInt32 = 0xfff0faff
    private static let pupilColor: UInt32 = 0xff40101e

    // MARK: - Body

    /// The body, top row first: o outline, l light facet, m middle facet,
    /// d dark facet, w core, k pupil, . nothing.
    private static let glyphRows = [
        "o.......o.......o",
        "oo.....olo.....oo",
        "olo...ollmo...omo",
        "olmo.ollmmdo.omdo",
        "olmmollmwmmdommdo",
        "ollmmlmwwwmdmmddo",
        "ollllmwwkwwmddddo",
        "ollmmlmwwwmdmmddo",
        ".olmmlmmwmmdmmdo.",
        "..olmmlmmmdmmdo..",
        "...olmmlmdmmdo...",
        "....oommlmdoo....",
        "......oodoo......",
    ].map(Array.init)

    /// Body cells relative to `position` (dy grows upward).
    public var glyph: [(dx: Int, dy: Int, color: UInt32)] {
        let body = Self.bodyColor(phase: phase)
        let light = Self.mixed(body, with: 0xff, by: 2, of: 5)
        let dark = Self.mixed(body, with: 0, by: 2, of: 5)
        return Self.glyphRows.enumerated().flatMap { row, symbols in
            symbols.enumerated().compactMap { column, symbol in
                let color: UInt32
                switch symbol {
                case "o": color = Self.outlineColor
                case "l": color = flashed(light)
                case "m": color = flashed(body)
                case "d": color = flashed(dark)
                case "w": color = flashed(Self.coreColor)
                case "k": color = flashed(Self.pupilColor)
                default: return nil
                }
                return (dx: column, dy: Self.glyphRows.count - 1 - row, color: color)
            }
        }
    }

    /// White on the tick of a hit, fading back as the flash runs out.
    private func flashed(_ color: UInt32) -> UInt32 {
        let duration = Creature.hitFlashDurationTicks
        return Self.mixed(color, with: 0xff, by: min(max(hitFlashTicks, 0), duration), of: duration)
    }

    /// Moves each colour channel `part / whole` of the way to `level`.
    private static func mixed(_ color: UInt32, with level: Int, by part: Int, of whole: Int) -> UInt32 {
        [0, 8, 16].reduce(color & 0xff00_0000) { result, shift in
            let channel = Int((color >> UInt32(shift)) & 0xff)
            return result | UInt32(channel + (level - channel) * part / whole) << UInt32(shift)
        }
    }

    // MARK: - Attack marks

    /// World cells of the attack marks: a pattern per attack in the windup,
    /// every cell of the areas in the strike.
    public var attackCells: [CellPosition] {
        guard let attack else { return [] }
        return attack.areas.flatMap { area in
            (0..<area.height).flatMap { dy in
                (0..<area.width).compactMap { dx in
                    attack.isStriking || Self.isMarked(attack.kind, dx: dx, dy: dy, width: area.width,
                                                       height: area.height, ticksRemaining: attack.ticksRemaining)
                        ? CellPosition(x: area.minX + dx, y: area.minY + dy) : nil
                }
            }
        }
    }

    private static func isMarked(_ kind: BossEncounter.AttackKind, dx: Int, dy: Int, width: Int, height: Int,
                                 ticksRemaining: Int) -> Bool {
        // Cells to the nearest side of the area.
        let insetX = min(dx, width - 1 - dx)
        let insetY = min(dy, height - 1 - dy)
        switch kind {
        case .shardBurst:
            // A diamond outline, and short corner brackets: the corners outside
            // the diamond are hit too.
            let onBracket = min(insetX, insetY) == 0 && max(insetX, insetY) < 3
            let halfHeight = max(1, (height - 1) / 2)
            return onBracket || insetX == max(0, halfHeight - insetY) * ((width - 1) / 2) / halfHeight
        case .prismBeam:
            // Dashes running along the top and bottom rows.
            return insetY == 0 && (dx + ticksRemaining / 2) % 6 < 4
        case .floorEruption:
            // Upright ticks that rise as the windup runs out.
            return dx % 3 == 0 && (dy + ticksRemaining / 2) % 6 < 3
        case .summon:
            return insetX == 0 && insetY == 0
        }
    }

    // MARK: - Drawing

    /// Calls `write` with the row-major pixel index and colour of every visible
    /// cell in draw order: the attack marks, then the body over them. The one
    /// projection every pixel path draws the boss with; row 0 is the top.
    func draw(columns: Int, rows: Int, cameraX: Int, cameraY: Int, write: (_ pixel: Int, _ color: UInt32) -> Void) {
        func plot(_ worldX: Int, _ worldY: Int, _ color: UInt32) {
            let x = worldX - cameraX + columns / 2
            let y = rows / 2 - 1 - worldY + cameraY
            guard (0..<columns).contains(x), (0..<rows).contains(y) else { return }
            write(y * columns + x, color)
        }
        if let attack {
            let color = Self.attackColor(attack.kind)
            for cell in attackCells {
                plot(cell.x, cell.y, color)
            }
        }
        for cell in glyph {
            plot(position.x + cell.dx, position.y + cell.dy, cell.color)
        }
    }

    // MARK: - Light

    /// First id of the boss lights, apart from those of cells, creatures, and
    /// effects.
    private static let firstLightId: UInt64 = 0x2000_0000_0000_0000

    /// The body's glow, and lights that fully cover the attack marks, so an
    /// attack is readable in the dark and behind terrain: they ignore occlusion.
    var lightSources: [RenderLightSource] {
        var lights: [RenderLightSource] = []
        func add(_ position: CellPosition, color: UInt32, radius: Int, intensity: Float) {
            lights.append(RenderLightSource(
                id: Self.firstLightId + UInt64(lights.count),
                type: .creature,
                position: position,
                color: FixturePixels.decodeMaterialColor(color),
                radius: Float(radius),
                castsOcclusion: false,
                intensity: intensity,
                shadowSoftness: 0
            ))
        }
        add(CellPosition(x: position.x + BossArena.bossBodyWidth / 2, y: position.y + BossArena.bossBodyHeight / 2),
            color: Self.bodyColor(phase: phase), radius: BossArena.bossBodyWidth * 2 / 3, intensity: 0.6)
        guard let attack else { return lights }
        for area in attack.areas {
            // Near-square tiles along the longer side, one light each.
            let side = min(area.width, area.height)
            let columns = (area.width + side - 1) / side
            let rows = (area.height + side - 1) / side
            for row in 0..<rows {
                for column in 0..<columns {
                    add(CellPosition(x: min(area.minX + column * side + side / 2, area.maxX),
                                     y: min(area.minY + row * side + side / 2, area.maxY)),
                        color: Self.attackColor(attack.kind), radius: side * 3 / 4 + 1, intensity: 0.85)
                }
            }
        }
        return lights
    }
}
