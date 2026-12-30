import SimulationCore

/// Draws the published joints of a creature into a 64 by 64 picture, 4 sub-pixels
/// per cell.
///
/// The picture depends only on the arguments of the call. The arithmetic is
/// integer, so every build and machine gives the same bytes.
///
/// A call allocates nothing while the rasterizer and the pixel array are each
/// uniquely held and the plans are built, which the first call does.
struct CreatureFigureRasterizer: Sendable {
    private typealias Plan = CreatureFigurePlan
    private typealias Point = FigureCanvas.Point
    private typealias Frame = FigureCanvas.Frame

    /// Scratch, overwritten by every call. The joints in canvas units.
    private var points: [Point] = []
    private var canvas = FigureCanvas()
    /// The colours of the creature being drawn, one per ink.
    private var palette: [SIMD4<UInt8>] = []

    /// Overwrites every byte of `pixels` (RGBA, row 0 on top, `FigureCanvas.byteCount`
    /// bytes) with the part of the figure in the 16 by 16 cells whose lower left one
    /// is `origin`. What lies outside is clipped, so a long body takes several calls.
    ///
    /// Alpha is the class mark of `FigureCanvas`, not opacity.
    mutating func rasterize(_ creature: RenderCreature, origin: CellPosition, into pixels: inout [UInt8]) {
        let plan = Plan.plan(for: creature.kind)
        let joints = creature.joints
        precondition(joints.count == plan.jointCount, "one position per joint")
        precondition(pixels.count == FigureCanvas.byteCount)
        points.removeAll(keepingCapacity: true)
        var index = 0
        while index < joints.count {
            points.append(FigureCanvas.point(joints[index], origin: origin))
            index += 1
        }
        canvas.clear()
        index = 0
        while index < plan.parts.count {
            draw(plan.parts[index], facing: creature.facing < 0 ? -1 : 1)
            index += 1
        }
        canvas.drawOutline()
        fillPalette(for: creature, plan: plan)
        canvas.writePixels(palette: palette, into: &pixels)
    }

    /// The body shows a hit flash, else ice, else the tint of a wind-up, else its own
    /// colours; a dying creature does not flash. The outline shows a wind-up over all
    /// of them, so neither a hit nor ice hides that a strike is coming.
    private mutating func fillPalette(for creature: RenderCreature, plan: CreatureFigurePlan) {
        let isFlashing = creature.hitFlashTicks > 0 && creature.animationState != .death
        let base = isFlashing ? plan.flash : creature.isFrozen ? plan.frozen : plan.normal
        let isTinted = creature.windUpProgress > 0 && !isFlashing && !creature.isFrozen
        palette.removeAll(keepingCapacity: true)
        var ink = 0
        while ink < base.count {
            palette.append(isTinted ? Plan.windUpTint(base[ink], progress: creature.windUpProgress) : base[ink])
            ink += 1
        }
        if creature.windUpProgress > 0 {
            let outline = Int(FigureCanvas.outlineInk)
            palette[outline] = Plan.windUpOutline(plan.normal[outline], progress: creature.windUpProgress)
        }
    }

    private mutating func draw(_ part: CreatureFigurePlan.Part, facing: Int) {
        let frame = frame(of: part.bone, facing: facing)
        switch part.shape {
        case .capsule(let start, let end, let startRadius, let endRadius):
            canvas.addCapsule(point(start, frame), point(end, frame), startRadius, endRadius)
        case .polygon(let corners):
            var index = 0
            while index < corners.count {
                canvas.polygon[index] = point(corners[index], frame)
                index += 1
            }
            canvas.addPolygon(cornerCount: corners.count)
        case .spot(let corner, let radius):
            let center = point(corner, frame)
            canvas.addCapsule(center, center, radius, radius)
        case .mark(let corner, let columns, let rows):
            stamp(point(corner, frame), columns: columns, rows: rows, facing: facing, ink: part.tones.mid)
            return
        }
        canvas.paint(part.tones)
    }

    private mutating func stamp(_ corner: FigureCanvas.Point, columns: Int, rows: Int, facing: Int, ink: UInt8) {
        var row = 0
        while row < rows {
            var column = 0
            while column < columns {
                canvas.stamp(corner + Point(x: facing * column * FigureCanvas.unitsPerPixel,
                                            y: -row * FigureCanvas.unitsPerPixel), ink)
                column += 1
            }
            row += 1
        }
    }

    private func point(_ corner: CreatureFigurePlan.Corner, _ frame: FigureCanvas.Frame) -> FigureCanvas.Point {
        frame.at(points[corner.joint], corner.forward, corner.up)
    }

    /// The axes of a part: level, then turned as far as its bone is from the
    /// bone's reference direction, then mirrored to face left.
    private func frame(of bone: CreatureFigurePlan.Bone?, facing: Int) -> FigureCanvas.Frame {
        guard let bone, let direction = Point.unit(points[bone.to] - points[bone.from]) else {
            return Frame(forward: Point(x: facing * Point.one, y: 0), up: Point(x: 0, y: -Point.one))
        }
        let turned = Point(x: facing * direction.x, y: -direction.y)
        let cosine = Point.roundedDivide(bone.reference.dot(turned), by: Point.one)
        let sine = Point.roundedDivide(bone.reference.cross(turned), by: Point.one)
        let isOver = bone.isUpKept && cosine < 0
        return Frame(forward: Point(x: facing * cosine, y: -sine),
                     up: Point(x: facing * (isOver ? sine : -sine), y: isOver ? cosine : -cosine))
    }
}
