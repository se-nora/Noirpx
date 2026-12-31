import CoreGraphics
import CoreText
import Foundation
import ImageIO
import SimulationCore
import UniformTypeIdentifiers
import XCTest
@testable import CaptureComparison

/// Opt-in evidence for the witch pose: stick figures posed by `WitchMotion`,
/// with a `RagdollBody` moving the free joints. It asserts nothing about the look.
final class WitchPoseEvidenceTests: XCTestCase {
    private static let videoWidth = 960
    private static let videoHeight = 540
    /// 16 px per cell.
    private static let unitsPerPixel: CGFloat = 16
    /// Her box in pixels.
    private static let boxSize = CGSize(width: CGFloat(FixtureCharacter.width) * unitsPerPixel,
                                        height: CGFloat(FixtureCharacter.height) * unitsPerPixel)
    /// The height of cell row 0 in a video frame.
    private static let videoBaseline: CGFloat = 64

    /// NOIRPX_WITCH_POSE_EVIDENCE=<absolute directory>. Writes `overview.png`
    /// and `motion.mp4` there.
    func testWritePictureAndClip() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["NOIRPX_WITCH_POSE_EVIDENCE"] else {
            throw XCTSkip("Set NOIRPX_WITCH_POSE_EVIDENCE=<absolute directory> to write the picture and clip.")
        }
        guard path.hasPrefix("/") else { return XCTFail("not an absolute directory: \(path)") }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try writeOverview(to: directory.appendingPathComponent("overview.png"))

        let ffmpeg = try FFmpegLocator.resolve(explicit: nil, environment: environment,
                                               pathLookup: findExecutable)
        // The stream takes over SIGINT and SIGTERM; all three are restored.
        let previousPipe = signal(SIGPIPE, SIG_IGN)
        let previousInterrupt = signal(SIGINT, SIG_DFL)
        let previousTerminate = signal(SIGTERM, SIG_DFL)
        defer {
            signal(SIGPIPE, previousPipe)
            signal(SIGINT, previousInterrupt)
            signal(SIGTERM, previousTerminate)
        }
        let stream = try FFmpegStream(ffmpegPath: ffmpeg, width: Self.videoWidth, height: Self.videoHeight,
                                      framesPerSecond: 60,
                                      outPath: directory.appendingPathComponent("motion.mp4").path)
        do {
            try writeClip { try stream.write($0) }
            try stream.finish()
        } catch {
            throw stream.abort(after: error)
        }
    }

    // MARK: - Overview picture

    private struct Figure {
        var label: String
        var joints: [FixedPoint]
        var origin: FixedPoint
        /// Cells from the box down to the ground line.
        var groundDrop: Int
    }

    private func writeOverview(to url: URL) throws {
        var rows: [[Figure]] = [[]]
        for facing in [RagdollFacing.right, .left] {
            rows[0] += [
                try still(.idle, facing: facing), try still(.rising, facing: facing),
                try still(.falling, facing: facing), try still(.levitating, facing: facing),
            ]
        }
        for facing in [RagdollFacing.right, .left] {
            let phases = try runPhases(facing: facing)
            rows.append(Array(phases[0..<8]))
            rows.append(Array(phases[8..<16]))
        }

        let panelWidth = 176
        let panelHeight = 352
        let canvas = try Canvas(width: 8 * panelWidth, height: rows.count * panelHeight + 64)
        canvas.text("witch pose: orange near limbs, blue far limbs, white torso, purple hat, yellow wand, "
                    + "green free joints. 16 px per cell; last row 1 px per cell", x: 8,
                    y: CGFloat(canvas.height - 16))
        for (rowIndex, row) in rows.enumerated() {
            let bottom = CGFloat(canvas.height - 24 - (rowIndex + 1) * panelHeight)
            for (column, figure) in row.enumerated() {
                let left = CGFloat(column * panelWidth)
                let boxBottom = bottom + 56
                canvas.outline(CGRect(origin: CGPoint(x: left + (CGFloat(panelWidth) - Self.boxSize.width) / 2, y: boxBottom),
                                      size: Self.boxSize), Palette.box)
                canvas.fill(CGRect(x: left + 4, y: boxBottom - CGFloat(figure.groundDrop * 16) - 2,
                                   width: CGFloat(panelWidth - 8), height: 2), Palette.ground)
                canvas.text(figure.label, x: left + 4, y: bottom + 6)
                draw(figure.joints, on: canvas) { point in
                    CGPoint(x: left + CGFloat(panelWidth / 2) + CGFloat(point.x - figure.origin.x) / Self.unitsPerPixel,
                            y: boxBottom + CGFloat(point.y - figure.origin.y) / Self.unitsPerPixel)
                }
            }
        }
        canvas.text("1x", x: 8, y: 12)
        for (index, figure) in rows.joined().enumerated() {
            drawCells(figure, on: canvas, left: 40 + index * 12, bottom: 14)
        }
        try canvas.writePNG(to: url)
    }

    /// One state held long enough to be reached, with the box moving as it would.
    private func still(_ state: WitchMotion.State, facing: RagdollFacing) throws -> Figure {
        var position = CellPosition(x: 0, y: state == .falling ? 20 : 0)
        var witch = try Witch(at: position)
        let ground = columns(-16...16, top: 0)
        for _ in 0..<60 {
            try witch.tick(input(facing: facing), at: position, solid: ground)
        }
        if state != .idle {
            let rise = state == .falling ? -1 : 1
            for tick in 0..<14 {
                position = CellPosition(x: 0, y: position.y + rise)
                try witch.tick(input(dy: rise, groundedBefore: tick == 0, groundedAfter: false,
                                     verticalDirection: rise, isLevitating: state == .levitating,
                                     facing: facing),
                               at: position, solid: ground)
            }
        }
        XCTAssertEqual(witch.motion.state, state)
        return Figure(label: "\(state) \(letter(facing))", joints: witch.body.positions,
                      origin: witch.origin, groundDrop: state == .idle ? 0 : 2)
    }

    /// Sixteen consecutive ticks of a run that has been going for two cycles.
    private func runPhases(facing: RagdollFacing) throws -> [Figure] {
        let step = facing == .right ? 1 : -1
        var position = CellPosition(x: 0, y: 0)
        var witch = try Witch(at: position)
        let ground = columns(-64...64, top: 0)
        for _ in 0..<30 {
            try witch.tick(input(facing: facing), at: position, solid: ground)
        }
        var figures: [Figure] = []
        for tick in 0..<48 {
            position = CellPosition(x: position.x + step, y: 0)
            try witch.tick(input(dx: step, facing: facing), at: position, solid: ground)
            XCTAssertEqual(witch.motion.state, .run)
            if tick >= 32 {
                figures.append(Figure(label: "run \(letter(facing)) p=\(witch.motion.phase)",
                                      joints: witch.body.positions, origin: witch.origin, groundDrop: 0))
            }
        }
        return figures
    }

    // MARK: - Clip

    private func writeClip(_ write: ([UInt8]) throws -> Void) throws {
        try writeRun(framesPerTick: 1, ticks: 96, caption: "1: run, 1 frame per tick", write)
        try writeRun(framesPerTick: 4, ticks: 32, caption: "2: run, 4 frames per tick", write)

        let steps = columns(-16...11, top: 0).union(columns(12...23, top: 1))
            .union(columns(24...35, top: 3)).union(columns(36...64, top: 6))
        try writeCharacter(solid: steps, framesPerTick: 4, runTicks: 42, jumpTick: nil,
                           caption: "3: step-ups of 1, 2, 3 cells, 4 frames per tick", write)

        for framesPerTick in [1, 4] {
            try writeCharacter(solid: columns(-16...64, top: 0), framesPerTick: framesPerTick,
                               runTicks: 40, jumpTick: 8,
                               caption: "4: jump, fall, landing, \(framesPerTick) frame(s) per tick", write)
        }
    }

    private func writeRun(framesPerTick: Int, ticks: Int, caption: String,
                          _ write: ([UInt8]) throws -> Void) throws {
        var position = CellPosition(x: 0, y: 0)
        var witch = try Witch(at: position)
        let ground = columns(-16...160, top: 0)
        for _ in 0..<30 {
            try witch.tick(input(), at: position, solid: ground)
        }
        for tick in 1...ticks {
            position = CellPosition(x: tick, y: 0)
            try witch.tick(input(dx: 1), at: position, solid: ground)
            // The camera stands still and turns a page every 40 cells.
            let frame = try videoFrame(witch, solid: ground, cameraLeft: tick / 40 * 40 - 8,
                                       caption: "\(caption) | tick \(tick)")
            for _ in 0..<framesPerTick { try write(frame) }
        }
    }

    /// A real `FixtureCharacter` runs right for `runTicks`, then stands.
    private func writeCharacter(solid: Set<CellPosition>, framesPerTick: Int, runTicks: Int, jumpTick: Int?,
                                caption: String, _ write: ([UInt8]) throws -> Void) throws {
        var simulation = Simulation(seed: 42)
        for cell in solid {
            try simulation.enqueue(.init(tick: 1, position: cell, material: .solid))
        }
        try simulation.advance(activeChunks: ChunkRegion(x: 100...100, y: 100...100))
        let snapshot = simulation.snapshot

        var character = FixtureCharacter(position: CellPosition(x: 0, y: 0))
        var witch = try Witch(at: character.position)
        for tick in -30..<(runTicks + 12) {
            let horizontal = (0..<runTicks).contains(tick) ? 1 : 0
            let before = character
            try character.advance(snapshot: snapshot, horizontal: horizontal, jump: tick == jumpTick)
            try witch.tick(WitchMotionInput(before: before, after: character, horizontal: horizontal),
                           at: character.position, solid: solid)
            guard tick >= 0 else { continue }
            let frame = try videoFrame(witch, solid: solid, cameraLeft: -8,
                                       caption: "\(caption) | tick \(tick)")
            for _ in 0..<framesPerTick { try write(frame) }
        }
    }

    private func videoFrame(_ witch: Witch, solid: Set<CellPosition>, cameraLeft: Int,
                            caption: String) throws -> [UInt8] {
        let canvas = try Canvas(width: Self.videoWidth, height: Self.videoHeight)
        for column in 0..<(Self.videoWidth / 16) {
            for y in -4..<8 where solid.contains(CellPosition(x: cameraLeft + column, y: y)) {
                let cell = CGRect(x: CGFloat(column * 16), y: Self.videoBaseline + CGFloat(y * 16),
                                  width: 16, height: 16)
                // Alternate columns are the ground marks.
                canvas.fill(cell, (cameraLeft + column) & 1 == 0 ? Palette.ground : Palette.groundDark)
            }
        }
        let cameraOrigin = CGFloat(cameraLeft * 256)
        let screen = { (point: FixedPoint) -> CGPoint in
            CGPoint(x: (CGFloat(point.x) - cameraOrigin) / Self.unitsPerPixel,
                    y: Self.videoBaseline + CGFloat(point.y) / Self.unitsPerPixel)
        }
        let boxBottom = screen(witch.origin)
        canvas.outline(CGRect(origin: CGPoint(x: boxBottom.x - Self.boxSize.width / 2, y: boxBottom.y),
                              size: Self.boxSize), Palette.box)
        draw(witch.body.positions, on: canvas, screen)
        canvas.text("\(caption) | \(witch.motion.state) phase \(witch.motion.phase)", x: 8,
                    y: CGFloat(Self.videoHeight - 16))
        return canvas.pixels
    }

    // MARK: - Figures

    private struct Witch {
        private(set) var motion = WitchMotion()
        private(set) var body: RagdollBody
        private(set) var origin: FixedPoint
        private var pose = WitchRig.referencePose
        private var world = WitchRig.referencePose

        init(at position: CellPosition) throws {
            origin = WitchRig.boxOrigin(at: position)
            WitchRig.writeWorldPose(WitchRig.referencePose, boxOrigin: origin, into: &world)
            body = try RagdollBody(rig: WitchRig.rig, pose: world, facing: .right)
        }

        mutating func tick(_ input: WitchMotionInput, at position: CellPosition,
                           solid: Set<CellPosition>) throws {
            motion.advance(input)
            if motion.facing != body.facing {
                WitchRig.writePose(body.positions, from: body.facing, to: motion.facing, into: &world)
                try body.place(world, facing: motion.facing)
            }
            origin = WitchRig.boxOrigin(at: position)
            motion.writePose(into: &pose)
            WitchRig.writeWorldPose(pose, boxOrigin: origin, into: &world)
            for joint in WitchRig.drivenJoints {
                try body.drive(joint: joint.rawValue, to: world[joint.rawValue])
            }
            body.step { solid.contains($0) }
        }
    }

    private func input(dx: Int = 0, dy: Int = 0, groundedBefore: Bool = true, groundedAfter: Bool = true,
                       verticalDirection: Int = 0, isLevitating: Bool = false,
                       facing: RagdollFacing = .right) -> WitchMotionInput {
        WitchMotionInput(dx: dx, dy: dy, groundedBefore: groundedBefore, groundedAfter: groundedAfter,
                         verticalDirection: verticalDirection, isLevitating: isLevitating, facing: facing,
                         landingImpact: 0)
    }

    /// Four rows of solid cells under `top` in each column of `columns`, or up
    /// to `top` from the same bottom row.
    private func columns(_ columns: ClosedRange<Int>, top: Int) -> Set<CellPosition> {
        var cells: Set<CellPosition> = []
        for x in columns {
            for y in -4..<top {
                cells.insert(CellPosition(x: x, y: y))
            }
        }
        return cells
    }

    private func letter(_ facing: RagdollFacing) -> String {
        facing == .right ? "R" : "L"
    }

    /// Back to front: far limbs, cloth and hair, torso, hat, near limbs, wand.
    private static let strokes: [(color: CGColor, joints: [WitchRig.Joint])] = [
        (Palette.far, [.chest, .elbowFar, .handFar]),
        (Palette.far, [.root, .kneeFar, .footFar]),
        (Palette.cloth, [.root, .hemFront, .hemBack, .root]),
        (Palette.cloth, [.head, .hairTip, .chest]),
        (Palette.torso, [.root, .chest, .head]),
        (Palette.hat, [.hatBack, .hatBase, .hatFront, .hatTip, .hatBack]),
        (Palette.near, [.root, .kneeNear, .footNear]),
        (Palette.near, [.chest, .elbowNear, .handNear]),
        (Palette.wand, [.handNear, .wandTip]),
    ]

    private func draw(_ joints: [FixedPoint], on canvas: Canvas, _ screen: (FixedPoint) -> CGPoint) {
        for stroke in Self.strokes {
            canvas.polyline(stroke.joints.map { screen(joints[$0.rawValue]) }, stroke.color, width: 3)
        }
        // The head and the soles at their ground radius.
        for (joint, groundRadius, color) in [(WitchRig.Joint.head, 216, Palette.torso),
                                             (.footFar, 128, Palette.far), (.footNear, 128, Palette.near)] {
            let radius = CGFloat(groundRadius) / Self.unitsPerPixel
            let center = screen(joints[joint.rawValue])
            canvas.ring(CGRect(x: center.x - radius, y: center.y - radius,
                               width: 2 * radius, height: 2 * radius), color)
        }
        for joint in WitchRig.Joint.allCases where !WitchRig.drivenJoints.contains(joint) {
            let center = screen(joints[joint.rawValue])
            canvas.fill(CGRect(x: center.x - 2, y: center.y - 2, width: 5, height: 5), Palette.free)
        }
        let tip = screen(joints[WitchRig.Joint.wandTip.rawValue])
        canvas.fill(CGRect(x: tip.x - 3, y: tip.y - 3, width: 6, height: 6), Palette.wand)
    }

    /// The figure at 1 px per cell: each stroke as a line of cells.
    private func drawCells(_ figure: Figure, on canvas: Canvas, left: Int, bottom: Int) {
        canvas.fill(CGRect(x: left, y: bottom, width: FixtureCharacter.width, height: FixtureCharacter.height), Palette.box)
        canvas.fill(CGRect(x: left - 1, y: bottom - figure.groundDrop - 1, width: FixtureCharacter.width + 2, height: 1),
                    Palette.ground)
        for stroke in Self.strokes {
            let cells = stroke.joints.map { joint -> (x: Int, y: Int) in
                let point = figure.joints[joint.rawValue]
                return ((Int(point.x - figure.origin.x) + FixtureCharacter.width * 128) >> 8, Int(point.y - figure.origin.y) >> 8)
            }
            for (start, end) in zip(cells, cells.dropFirst()) {
                let length = max(abs(end.x - start.x), abs(end.y - start.y), 1)
                for step in 0...length {
                    let x = start.x + Int((Double((end.x - start.x) * step) / Double(length)).rounded())
                    let y = start.y + Int((Double((end.y - start.y) * step) / Double(length)).rounded())
                    canvas.fill(CGRect(x: left + x, y: bottom + y, width: 1, height: 1), stroke.color)
                }
            }
        }
    }

    private enum Palette {
        static let background = color(20, 18, 28)
        static let box = color(70, 66, 90)
        static let ground = color(150, 140, 110)
        static let groundDark = color(80, 74, 60)
        static let near = color(255, 140, 40)
        static let far = color(60, 130, 255)
        static let torso = color(240, 240, 240)
        static let hat = color(180, 90, 230)
        static let wand = color(255, 235, 80)
        static let cloth = color(130, 120, 150)
        static let free = color(80, 230, 120)

        private static func color(_ red: Int, _ green: Int, _ blue: Int) -> CGColor {
            CGColor(srgbRed: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255,
                    alpha: 1)
        }
    }

    /// An RGBA8 bitmap with y up and no antialiasing.
    private struct Canvas {
        let width: Int
        let height: Int
        private let context: CGContext

        init(width: Int, height: Int) throws {
            self.width = width
            self.height = height
            context = try XCTUnwrap(CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setShouldAntialias(false)
            fill(CGRect(x: 0, y: 0, width: width, height: height), Palette.background)
        }

        /// The rows from the top.
        var pixels: [UInt8] {
            let data = context.data!.assumingMemoryBound(to: UInt8.self)
            return Array(UnsafeBufferPointer(start: data, count: width * height * 4))
        }

        func fill(_ rect: CGRect, _ color: CGColor) {
            context.setFillColor(color)
            context.fill(rect)
        }

        func outline(_ rect: CGRect, _ color: CGColor) {
            context.setStrokeColor(color)
            context.stroke(rect, width: 2)
        }

        func ring(_ rect: CGRect, _ color: CGColor) {
            context.setStrokeColor(color)
            context.setLineWidth(2)
            context.strokeEllipse(in: rect)
        }

        func polyline(_ points: [CGPoint], _ color: CGColor, width: CGFloat) {
            context.setStrokeColor(color)
            context.setLineWidth(width)
            context.setLineCap(.round)
            context.addLines(between: points)
            context.strokePath()
        }

        func text(_ string: String, x: CGFloat, y: CGFloat) {
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String):
                    CTFontCreateWithName("Monaco" as CFString, 10, nil),
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): Palette.torso,
            ]
            context.textPosition = CGPoint(x: x, y: y)
            CTLineDraw(CTLineCreateWithAttributedString(
                NSAttributedString(string: string, attributes: attributes)), context)
        }

        func writePNG(to url: URL) throws {
            let image = try XCTUnwrap(context.makeImage())
            let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(
                url as CFURL, UTType.png.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(destination, image, nil)
            XCTAssertTrue(CGImageDestinationFinalize(destination), "cannot write \(url.path)")
        }
    }
}
