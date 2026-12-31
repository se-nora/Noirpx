/// The material a character's body throws up when it falls into a liquid or
/// lands hard on sand.
enum BodySplash {
    /// Liquid cells inside the body from which on it counts as immersed: one row of it.
    private static let immersedCellCount = FixtureCharacter.width
    /// The character's terminal speed. A faster entry, which only an edited
    /// save can hold, throws as much as this one.
    private static let maximumEntrySpeed = 12
    /// Outward Q8 speed of a throw.
    private static let sideImpulse: Int32 = 64
    /// Upward Q8 speed of the weakest throw.
    private static let baseRise: Int32 = 512
    /// Fall distance beyond the safe one at which a sand throw is largest.
    private static let maximumExcessFall = 48

    /// The throws of one character move, both states and `materialAt` on the
    /// snapshot that move read. At most two for a liquid and two for sand, one
    /// on each side; empty for a slow or short fall. `materialAt` returns
    /// `.empty` for a cell that cannot be read. `previous` is the queue as the
    /// tick began: the throws of the move before this one.
    static func materialThrows(before: FixtureCharacter, after: FixtureCharacter, previous: [MaterialThrow],
                               materialAt: (CellPosition) -> Material) -> [MaterialThrow] {
        liquidThrows(before: before, after: after, previous: previous, materialAt: materialAt)
            + sandThrows(after: after, materialAt: materialAt)
    }

    /// The tick a body faster than the safe landing speed becomes immersed.
    /// The surface rises beside and under the edges of the body, not under its
    /// middle column. A body whose previous move threw liquid was immersed by
    /// that move, however little of the surface row its throw has left.
    private static func liquidThrows(before: FixtureCharacter, after: FixtureCharacter, previous: [MaterialThrow],
                                     materialAt: (CellPosition) -> Material) -> [MaterialThrow] {
        // Capped before the negation, which traps on `Int.min`.
        let speed = after.landedThisTick
            ? after.lastLandingImpactVelocity : -max(after.verticalVelocity, -maximumEntrySpeed)
        guard speed > FixtureCharacter.safeLandingSpeed,
              !previous.contains(where: { $0.matter == .liquid }),
              !isImmersed(before.bodyRect, materialAt: materialAt),
              isImmersed(after.bodyRect, materialAt: materialAt) else { return [] }
        let excess = min(speed, maximumEntrySpeed) - FixtureCharacter.safeLandingSpeed - 1
        let margin = 2 + excess / 3
        let body = after.bodyRect
        let middleX = body.minX + FixtureCharacter.width / 2
        return sideThrows(left: body.minX - margin...middleX - 1, right: middleX + 1...body.maxX + margin,
                          rows: body.minY...body.maxY, rise: baseRise + 40 * Int32(excess),
                          cellLimit: margin + 2, matter: .liquid)
    }

    /// A landing that fell farther than the safe distance, with sand under the
    /// body. The cells the body rests on are never part of a throw.
    private static func sandThrows(after: FixtureCharacter,
                                   materialAt: (CellPosition) -> Material) -> [MaterialThrow] {
        let excess = min(after.lastLandingFallDistance - PlayerVitals.safeFallCells, maximumExcessFall)
        let body = after.bodyRect
        guard after.landedThisTick, excess > 0,
              (body.minX...body.maxX).contains(where: {
                  ThrownMatter.sand.contains(materialAt(CellPosition(x: $0, y: body.minY - 1)))
              }) else { return [] }
        let margin = 4 + excess / 12
        return sideThrows(left: body.minX - margin...body.minX - 1, right: body.maxX + 1...body.maxX + margin,
                          rows: body.minY - 3...body.minY + 2, rise: baseRise + 6 * Int32(excess),
                          cellLimit: margin, matter: .sand)
    }

    private static func isImmersed(_ body: CellRect, materialAt: (CellPosition) -> Material) -> Bool {
        var count = 0
        for y in body.minY...body.maxY {
            for x in body.minX...body.maxX where ThrownMatter.liquid.contains(materialAt(CellPosition(x: x, y: y))) {
                count += 1
                if count == immersedCellCount { return true }
            }
        }
        return false
    }

    private static func sideThrows(left: ClosedRange<Int>, right: ClosedRange<Int>, rows: ClosedRange<Int>,
                                   rise: Int32, cellLimit: Int, matter: ThrownMatter) -> [MaterialThrow] {
        [(left, -sideImpulse), (right, sideImpulse)].map { columns, sideways in
            MaterialThrow(cells: CellRect(minX: columns.lowerBound, minY: rows.lowerBound,
                                          maxX: columns.upperBound, maxY: rows.upperBound),
                          impulse: FixedPoint(x: sideways, y: rise), cellLimit: cellLimit, matter: matter)
        }
    }
}
