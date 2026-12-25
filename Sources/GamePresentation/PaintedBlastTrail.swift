import SimulationCore

/// Decides on which ticks a held explosion brush fires: at once on the press,
/// then each time the cursor is one radius (at least one cell) away from the
/// last blast, or after `repeatTicks`. Releasing forgets the trail.
public struct PaintedBlastTrail: Equatable, Sendable {
    /// Ticks after which a brush held near its last blast fires again.
    public static let repeatTicks = 15
    public private(set) var lastBlastCell: CellPosition?
    public private(set) var ticksSinceBlast = 0

    public init() {}

    /// The center of this tick's blast, if any. Call once per tick; the caller
    /// clears the paint press of `held` afterwards.
    public mutating func blastThisTick(held: HeldInput) -> CellPosition? {
        blastThisTick(paintHeld: held.paintHeld, paintCell: held.paintCell, paintPressed: held.paintPressed,
                      paintPressCell: held.paintPressCell, brushRadius: held.brushRadius)
    }

    /// The same rule on the separate held fields. `paintCell` counts only
    /// while `paintHeld`, `paintPressCell` only with `paintPressed`;
    /// `brushRadius` is at least 1.
    mutating func blastThisTick(paintHeld: Bool, paintCell: CellPosition?, paintPressed: Bool,
                                paintPressCell: CellPosition?, brushRadius: Int) -> CellPosition? {
        let heldCell = paintHeld ? paintCell : nil
        if paintPressed, let cell = heldCell ?? paintPressCell {
            return fire(at: cell)
        }
        guard paintHeld else {
            reset()
            return nil
        }
        guard let cell = heldCell else { return nil }
        ticksSinceBlast += 1
        if let last = lastBlastCell, ticksSinceBlast < Self.repeatTicks,
           !Self.isApart(cell, last, by: brushRadius) {
            return nil
        }
        return fire(at: cell)
    }

    public mutating func reset() { self = PaintedBlastTrail() }

    private mutating func fire(at cell: CellPosition) -> CellPosition {
        lastBlastCell = cell
        ticksSinceBlast = 0
        return cell
    }

    /// Whether the cells are `distance` or more apart. The per-axis checks come
    /// first, so the squares cannot overflow.
    private static func isApart(_ a: CellPosition, _ b: CellPosition, by distance: Int) -> Bool {
        let dx = abs(a.x - b.x)
        let dy = abs(a.y - b.y)
        return dx >= distance || dy >= distance || dx * dx + dy * dy >= distance * distance
    }
}

/// Brush work for the host to queue on the simulation.
public enum BrushAction: Equatable, Sendable {
    case stroke(from: CellPosition, to: CellPosition, radius: Int, material: SimulationCore.Material)
    case blast(center: CellPosition, radius: Int)

    /// The work of one click or drag segment. Nil with the explosion brush:
    /// the held path (`BrushAction.held`) owns every blast.
    public static func perCell(from start: CellPosition, to end: CellPosition, radius: Int,
                               material: SimulationCore.Material, explosionSelected: Bool) -> BrushAction? {
        guard !explosionSelected else { return nil }
        return .stroke(from: start, to: end, radius: radius, material: material)
    }

    /// The held brush's work for this tick: a blast when `trail` fires one, or
    /// a dab of `material` under the held cursor. `paintCell` counts only
    /// while `paintHeld`, `paintPressCell` only with `paintPressed`, and
    /// `brushRadius` is clamped to `1...BrushShape.maxRadius`. Call once per
    /// tick.
    public static func held(paintHeld: Bool, paintCell: CellPosition?, paintPressed: Bool,
                            paintPressCell: CellPosition?, brushRadius: Int, explosionSelected: Bool,
                            material: SimulationCore.Material, trail: inout PaintedBlastTrail) -> BrushAction? {
        let radius = BrushRadius.clamped(brushRadius)
        if explosionSelected {
            return trail.blastThisTick(paintHeld: paintHeld, paintCell: paintCell, paintPressed: paintPressed,
                                       paintPressCell: paintPressCell, brushRadius: radius)
                .map { .blast(center: $0, radius: radius) }
        }
        trail.reset()
        guard paintHeld, let paintCell else { return nil }
        return .stroke(from: paintCell, to: paintCell, radius: radius, material: material)
    }
}

extension HeldInput {
    /// The held brush's work for this tick (`BrushAction.held`). Call once per
    /// tick.
    public func brushAction(explosionSelected: Bool, material: SimulationCore.Material,
                            trail: inout PaintedBlastTrail) -> BrushAction? {
        BrushAction.held(paintHeld: paintHeld, paintCell: paintCell, paintPressed: paintPressed,
                         paintPressCell: paintPressCell, brushRadius: brushRadius,
                         explosionSelected: explosionSelected, material: material, trail: &trail)
    }
}

/// The radius steps of the size controls.
public enum BrushRadius {
    /// Fine at the small end, coarse at the large one.
    public static let steps = [1, 2, 3, 4, 5, 6, 8, 10, 12, 16, 20, 24, 32, 40, 48, 64, 80, 96, 112,
                               BrushShape.maxRadius]

    /// `radius` limited to `1...BrushShape.maxRadius`.
    public static func clamped(_ radius: Int) -> Int {
        max(1, min(BrushShape.maxRadius, radius))
    }

    /// The next step above `radius` for a positive `direction`, below it for a
    /// negative one; the result stays within `1...BrushShape.maxRadius`.
    public static func stepped(from radius: Int, direction: Int) -> Int {
        let clamped = Self.clamped(radius)
        if direction > 0 { return steps.first { $0 > clamped } ?? clamped }
        if direction < 0 { return steps.last { $0 < clamped } ?? clamped }
        return clamped
    }
}
