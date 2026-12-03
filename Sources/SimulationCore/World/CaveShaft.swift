/// One straight segment of a main descent through the caverns.
public struct CaveShaft: Equatable, Sendable {
    /// Interior empty column: inclusive column range [left, right], inclusive row range [top, bottom].
    /// top < bottom (grid row 0 = top of world).
    let interiorLeft: Int
    let interiorRight: Int
    let interiorTop: Int
    let interiorBottom: Int

    var width: Int { interiorRight - interiorLeft + 1 }
    var depth: Int { interiorBottom - interiorTop + 1 }

    func contains(_ x: Int, _ y: Int) -> Bool {
        x >= interiorLeft && x <= interiorRight && y >= interiorTop && y <= interiorBottom
    }
}
