import SimulationCore
@testable import GamePresentation

/// Poses, a drawing call and the palette for the witch rasteriser's tests.
enum WitchRasterizerFixtures {
    struct Pose {
        let name: String
        /// Q8, relative to the box origin, facing right, in joint order.
        let joints: [FixedPoint]
    }

    struct Picture: Equatable {
        let pixels: [UInt8]
        let origin: CellPosition

        func rgba(column: Int, row: Int) -> [UInt8] {
            let start = 4 * (row * WitchRasterizer.width + column)
            return Array(pixels[start..<(start + 4)])
        }

        func isEmpty(column: Int, row: Int) -> Bool {
            pixels[4 * (row * WitchRasterizer.width + column) + 3] == 0
        }
    }

    /// One listed colour: its character in the pinned pictures and its bytes.
    struct Color {
        let character: Character
        let rgba: [UInt8]
    }

    static let reference = Pose(name: "reference", joints: WitchRig.referencePose)
    /// On her back.
    static let lying = pose("lying", [
        (0, 208), (-480, 200), (-768, 224), (-915, 290), (-765, 518), (-1064, 63), (-1281, 391),
        (380, 445), (697, 128), (440, 295), (856, 128),
        (-215, 80), (-150, 327), (-202, 617), (-755, 285), (-1000, 210),
        (-408, 80), (480, 350), (495, 60),
    ])
    static let running = pose("running", [
        (0, 832), (0, 1312), (16, 1600), (0, 1760), (272, 1744), (-272, 1776), (-180, 2095),
        (342, 542), (512, 128), (201, 430), (-247, 441),
        (-85, 1033), (161, 1104), (383, 1297), (6, 1024), (237, 912),
        (-340, 1450), (120, 346), (-330, 435),
    ])
    static let rising = pose("rising", [
        (0, 960), (0, 1440), (16, 1728), (0, 1888), (272, 1872), (-272, 1904), (-200, 2211),
        (430, 833), (176, 464), (95, 521), (-208, 192),
        (178, 1209), (288, 1440), (291, 1734), (-250, 1296), (-240, 1040),
        (-150, 1380), (160, 485), (-190, 480),
    ])
    static let falling = pose("falling", [
        (0, 960), (0, 1440), (16, 1728), (0, 1888), (272, 1872), (-272, 1904), (-30, 2267),
        (372, 711), (224, 288), (165, 543), (-240, 352),
        (137, 1183), (336, 1344), (465, 1608), (-193, 1655), (-400, 1504),
        (-330, 1900), (400, 660), (-430, 675),
    ])
    static let all = [reference, lying, running, rising, falling]
    static let facings: [RagdollFacing] = [.right, .left]

    static let glowColors = [
        Color(character: "-", rgba: [80, 170, 210, 128]),
        Color(character: "+", rgba: [160, 232, 255, 128]),
        Color(character: "*", rgba: [240, 252, 255, 128]),
    ]
    static let litColors = [
        Color(character: "o", rgba: [12, 9, 17, 255]),
        Color(character: "0", rgba: [20, 14, 30, 255]),
        Color(character: "1", rgba: [36, 27, 52, 255]),
        Color(character: "2", rgba: [56, 42, 80, 255]),
        Color(character: "3", rgba: [84, 64, 114, 255]),
        Color(character: "4", rgba: [118, 92, 150, 255]),
        Color(character: "a", rgba: [138, 98, 92, 255]),
        Color(character: "b", rgba: [196, 150, 130, 255]),
        Color(character: "c", rgba: [228, 186, 160, 255]),
        Color(character: "h", rgba: [24, 18, 26, 255]),
        Color(character: "i", rgba: [44, 32, 44, 255]),
        Color(character: "j", rgba: [74, 54, 62, 255]),
        Color(character: "l", rgba: [34, 27, 30, 255]),
        Color(character: "m", rgba: [66, 52, 48, 255]),
        Color(character: "n", rgba: [102, 82, 70, 255]),
        Color(character: "w", rgba: [92, 60, 38, 255]),
        Color(character: "x", rgba: [138, 98, 62, 255]),
        Color(character: "y", rgba: [176, 134, 88, 255]),
        Color(character: "f", rgba: [50, 120, 66, 255]),
        Color(character: "F", rgba: [104, 196, 98, 255]),
        Color(character: "B", rgba: [196, 160, 70, 255]),
    ]

    /// The world joints of `pose` for a character at `position`.
    static func worldJoints(_ pose: Pose, facing: RagdollFacing = .right,
                            at position: CellPosition = CellPosition(x: 0, y: 0)) -> [FixedPoint] {
        var turned = pose.joints
        WitchRig.writePose(pose.joints, from: .right, to: facing, into: &turned)
        var joints = turned
        WitchRig.writeWorldPose(turned, boxOrigin: WitchRig.boxOrigin(at: position), into: &joints)
        return joints
    }

    /// Draws with a new rasteriser.
    static func draw(_ joints: [FixedPoint], facing: RagdollFacing = .right, isHatWorn: Bool = true,
                     isWandHeld: Bool = true) -> Picture {
        var rasterizer = WitchRasterizer()
        var pixels = [UInt8](repeating: 0, count: WitchRasterizer.byteCount)
        let origin = rasterizer.rasterize(joints: joints, facing: facing, isHatWorn: isHatWorn,
                                          isWandHeld: isWandHeld, into: &pixels)
        return Picture(pixels: pixels, origin: origin)
    }

    /// `points` are written for the figure of `WitchRig.referenceHeight`.
    private static func pose(_ name: String, _ points: [(Int32, Int32)]) -> Pose {
        Pose(name: name, joints: points.map { FixedPoint(x: WitchRig.scaled($0.0), y: WitchRig.scaled($0.1)) })
    }
}
