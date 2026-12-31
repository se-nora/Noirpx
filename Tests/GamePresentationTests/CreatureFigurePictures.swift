@testable import GamePresentation
@testable import SimulationCore

/// Creatures in every state a frame can show them in, and pictures of them.
enum CreatureFigurePictures {
    enum Act: CaseIterable {
        case idle, walk, stride, windUp, attack, flash, frozen, dying
    }

    /// What the rasterizer draws of one creature, put together from as many
    /// 16 by 16 cell windows as its reach takes. Rows run down.
    struct Picture: Equatable {
        /// World pixel of the upper left corner, y up.
        let left, top: Int
        let width, height: Int
        var pixels: [UInt8]

        func rgba(column: Int, row: Int) -> SIMD4<UInt8> {
            guard (0..<width).contains(column), (0..<height).contains(row) else { return .zero }
            let start = 4 * (row * width + column)
            return SIMD4(pixels[start], pixels[start + 1], pixels[start + 2], pixels[start + 3])
        }

        /// The painted pixels, as (column, row).
        var painted: [SIMD2<Int>] {
            (0..<height).flatMap { row in (0..<width).map { SIMD2($0, row) } }
                .filter { rgba(column: $0.x, row: $0.y).w != FigureCanvas.emptyAlpha }
        }
    }

    /// Cells of a window without the margin in which the outline can lack a neighbour.
    private static let windowStep = 14

    /// `kind` in `act`, or nil for a wind-up that the kind does not have.
    static func creature(_ kind: Creature.Kind, _ act: Act, facing: Int,
                         at position: CellPosition = CellPosition(x: 60, y: 40)) -> Creature? {
        var creature = Creature(id: 1, kind: kind, position: position, direction: facing)
        creature.stateTicks = 40
        let interval = species(for: kind).moveInterval
        switch act {
        case .idle:
            break
        case .walk, .stride:
            creature.state = .chase
            creature.velocity = SIMD2(Int32(facing), 0)
            creature.phase = act == .walk ? 10 * interval : 13 * interval
            if act == .stride { creature.position = CellPosition(x: position.x + facing, y: position.y) }
            if CreatureAnatomy.anatomy(for: kind).plan == .hopper { creature.movementPhase = act == .walk ? -4 : -2 }
        case .windUp:
            guard species(for: kind).windUpTicks > 0 else { return nil }
            creature.state = .windingUp
            creature.windUpRemaining = 1
        case .attack:
            creature.state = .attack
            creature.phase = 2
        case .flash:
            creature.hitFlashTicksRemaining = Creature.hitFlashDurationTicks
        case .frozen:
            creature.statuses[.frozen] = StatusEffect(status: .frozen, remainingTicks: 30, source: .materialIce,
                                                      potency: 1)
        case .dying:
            creature.state = .dead
            creature.diedThisTick = true
        }
        return creature
    }

    /// The same worm, coiled up under and behind its head in rows of `columns` cells.
    static func coiled(_ creature: Creature, columns: Int = 6) -> Creature {
        guard let body = creature.segmentedBody else { return creature }
        let facing = creature.direction < 0 ? -1 : 1
        var cells: [CellPosition] = []
        var row = 0
        while cells.count < body.segments.count {
            for step in 0..<columns {
                let column = row.isMultiple(of: 2) ? step : columns - 1 - step
                cells.append(CellPosition(x: body.headPosition.x - facing * column, y: body.headPosition.y - 2 * row))
            }
            cells.append(CellPosition(x: cells[cells.count - 1].x, y: body.headPosition.y - 2 * row - 1))
            row += 1
        }
        var creature = creature
        creature.segmentedBody = Creature.SegmentedBody(
            segments: cells.prefix(body.segments.count).map { Creature.WormSegment(position: $0) })
        return creature
    }

    /// `creature` as a frame publishes it.
    static func published(_ creature: Creature) -> RenderCreature? {
        var tracking = CreatureAnimationTracking()
        return CreatureFigureFixture.frame([creature], tick: 100, tracking: &tracking).creatures.first
    }

    /// The picture of the reach of `creature` and of `margin` cells all round it.
    static func draw(_ creature: RenderCreature, margin: Int = 0) -> Picture {
        let reach = CreatureFigurePlan.plan(for: creature.kind).cells(around: creature.joints)
        let cells = GamePresentation.CellRect(minX: reach.minX - margin, minY: reach.minY - margin,
                                              maxX: reach.maxX + margin, maxY: reach.maxY + margin)
        let scale = FigureCanvas.pixelsPerCell
        var picture = Picture(left: scale * cells.minX, top: scale * (cells.maxY + 1) - 1,
                              width: scale * (cells.maxX - cells.minX + 1),
                              height: scale * (cells.maxY - cells.minY + 1), pixels: [])
        picture.pixels = [UInt8](repeating: 0, count: 4 * picture.width * picture.height)
        for y in stride(from: cells.minY, through: cells.maxY, by: windowStep) {
            for x in stride(from: cells.minX, through: cells.maxX, by: windowStep) {
                let window = window(creature, origin: CellPosition(x: x - 1, y: y - 1))
                for row in scale..<(FigureCanvas.height - scale) {
                    for column in scale..<(FigureCanvas.width - scale) {
                        let worldX = scale * (x - 1) + column
                        let worldY = scale * (y - 1) + FigureCanvas.height - 1 - row
                        let to = (column: worldX - picture.left, row: picture.top - worldY)
                        guard (0..<picture.width).contains(to.column), (0..<picture.height).contains(to.row) else {
                            continue
                        }
                        for channel in 0..<4 {
                            picture.pixels[4 * (to.row * picture.width + to.column) + channel] =
                                window[4 * (row * FigureCanvas.width + column) + channel]
                        }
                    }
                }
            }
        }
        return picture
    }

    /// The bytes of one window, from a new rasterizer.
    static func window(_ creature: RenderCreature, origin: CellPosition) -> [UInt8] {
        var rasterizer = CreatureFigureRasterizer()
        var pixels = [UInt8](repeating: 77, count: FigureCanvas.byteCount)
        rasterizer.rasterize(creature, origin: origin, into: &pixels)
        return pixels
    }
}
