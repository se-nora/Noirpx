/// A placed vertical descent shaft with its interior bounds and wall ring.
public struct CaveShaft: Equatable, Sendable {
    /// Interior empty column: inclusive column range [left, right], inclusive row range [top, bottom].
    /// top < bottom (grid row 0 = top of world).
    let interiorLeft: Int
    let interiorRight: Int
    let interiorTop: Int
    let interiorBottom: Int

    /// Wall ring bounds (includes 2-cell flank walls on each side + 1 cell above top / below bottom).
    var wallRing: Rect {
        Rect(
            minX: interiorLeft - 2,
            maxX: interiorRight + 2,
            minY: interiorTop - 1,
            maxY: interiorBottom + 1
        )
    }

    var width: Int { interiorRight - interiorLeft + 1 }
    var depth: Int { interiorBottom - interiorTop + 1 }

    func contains(_ x: Int, _ y: Int) -> Bool {
        x >= interiorLeft && x <= interiorRight && y >= interiorTop && y <= interiorBottom
    }
}
