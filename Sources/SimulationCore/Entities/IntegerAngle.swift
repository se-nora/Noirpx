/// Rotation by whole steps of 1/256 turn, the same on every machine.
///
/// Angles count counterclockwise with y up and wrap, so any integer is valid.
enum IntegerAngle {
    static let fullTurn = 256
    /// The value of `sine` and `cosine` that stands for 1.
    static let one: Int64 = 16384

    /// The first quarter of the sine, both ends included, scaled by `one`.
    private static let quarterSine: [Int64] = [
        0, 402, 804, 1205, 1606, 2006, 2404, 2801, 3196, 3590, 3981, 4370, 4756,
        5139, 5520, 5897, 6270, 6639, 7005, 7366, 7723, 8076, 8423, 8765, 9102, 9434,
        9760, 10080, 10394, 10702, 11003, 11297, 11585, 11866, 12140, 12406, 12665, 12916, 13160,
        13395, 13623, 13842, 14053, 14256, 14449, 14635, 14811, 14978, 15137, 15286, 15426, 15557,
        15679, 15791, 15893, 15986, 16069, 16143, 16207, 16261, 16305, 16340, 16364, 16379, 16384,
    ]

    static func sine(_ angle: Int) -> Int64 {
        let step = angle & 255
        switch step {
        case 0...64: return quarterSine[step]
        case 65...128: return quarterSine[128 - step]
        case 129...192: return -quarterSine[step - 128]
        default: return -quarterSine[256 - step]
        }
    }

    static func cosine(_ angle: Int) -> Int64 { sine(angle &+ 64) }

    /// `amplitude` times the sine, rounded.
    static func wave(_ angle: Int, amplitude: Int) -> Int {
        Int(IntegerMath.roundedDivide(Int64(amplitude) * sine(angle), by: one))
    }

    /// `offset` turned by `angle`. Its length changes by rounding only, by less
    /// than 1 Q8 for offsets of up to 16 cells.
    static func rotate(_ offset: FixedPoint, by angle: Int) -> FixedPoint {
        let (sine, cosine) = (sine(angle), cosine(angle))
        let (x, y) = (Int64(offset.x), Int64(offset.y))
        return FixedPoint(x: Int32(IntegerMath.roundedDivide(x * cosine - y * sine, by: one)),
                          y: Int32(IntegerMath.roundedDivide(x * sine + y * cosine, by: one)))
    }
}
