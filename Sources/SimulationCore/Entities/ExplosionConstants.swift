/// Maximum depth of chained explosion processing per tick.
internal let maxChainDepth = 8

/// Maximum number of cells that can be destroyed by a single explosion (including chains).
/// A painted blast is exempt; the chain explosions it starts are not.
internal let maxBlastCellsPerTick = 512

/// Power of a painted blast before its radius is added.
public let paintedBlastBasePower = 280

/// Power of the blast the paint tool places with a brush of `radius`: enough to
/// remove rock out to most of the radius at every brush size.
public func paintedBlastPower(radius: Int) -> Int {
    paintedBlastBasePower + radius
}

/// Percent of the blast power that still reaches a cell on the rim
/// (`dx*dx + dy*dy == radius*radius`); the power falls off linearly in the
/// squared distance from full at the origin to this share at the rim.
internal let blastRimPowerPercent = 50

/// Percent of its hardness a destructible cell that survives the blast takes
/// out of the power travelling through it to the cells behind it.
internal let blastAbsorptionPercent = 50

/// Absorption of a cell that stops the blast entirely (an indestructible cell):
/// nothing behind it on the line is reached.
internal let blastBlocked = Int.max

/// Power of a blast of `power` and squared radius `radiusSquared` at squared
/// distance `distanceSquared` from its origin, before absorption: `power` at
/// the origin, falling linearly in the squared distance to
/// `blastRimPowerPercent` percent of `power` at the rim. Integer arithmetic:
/// the subtracted amount is truncated, so the power rounds up.
internal func blastFalloffPower(power: Int, radiusSquared r2: Int, distanceSquared d2: Int) -> Int {
    guard d2 > 0 else { return power }
    return power - (power * d2 * (100 - blastRimPowerPercent)) / (r2 * 100)
}

/// Minor-axis offset of step `i` (`1 <= i < major`) on the integer line from a
/// blast origin to a cell `major` cells away along its major axis and `minor`
/// along its minor axis, rounded half up. The line is mirror and transpose
/// symmetric and 8-connected.
internal func blastLineMinor(step i: Int, major: Int, minor: Int) -> Int {
    (2 * i * minor + major) / (2 * major)
}