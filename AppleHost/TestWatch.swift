#if os(macOS)
import AppKit
import GamePresentation
import os
import SimulationCore

/// Shows what the hosted tests are doing in the test host's window.
///
/// Tests keep the main thread busy, so a background thread draws the latest
/// published bundle of the newest `GameModel` onto a layer above the window's
/// content. It only reads published (immutable) bundles and no test waits for
/// drawing: frames the test outruns are skipped. Cells, creatures and a marker
/// for the character; no lighting or HUD. On for every hosted test run.
enum TestWatch {
    /// On in an XCTest host unless `NOIRPX_TEST_WATCH=0` (from `xcodebuild`:
    /// `TEST_RUNNER_NOIRPX_TEST_WATCH=0`); never on outside one.
    static let isEnabled = HostView.isXCTestHost
        && ProcessInfo.processInfo.environment["NOIRPX_TEST_WATCH"] != "0"

    /// The newest model's publications. Weak, so watching never keeps a test's
    /// model or worker alive.
    private struct Source {
        weak var buffer: DoubleBuffer<SnapshotBundle>?
        var testName = ""
    }

    private static let source = OSAllocatedUnfairLock(uncheckedState: Source())

    /// The overlay layer. Created and attached on the main thread; after that
    /// only the drawing thread changes it, inside explicit transactions.
    private final class Screen: @unchecked Sendable {
        let picture = CALayer()
        let caption = CATextLayer()
    }

    @MainActor private static var screen: Screen?

    /// Names the running test and forgets the previous test's model, so a name
    /// never sits over another test's game.
    static func testWillStart(_ name: String) {
        source.withLockUnchecked {
            $0.testName = name
            $0.buffer = nil
        }
    }

    /// Makes `buffer` the watched one and attaches the overlay once the host
    /// window exists.
    @MainActor
    static func watch(_ buffer: DoubleBuffer<SnapshotBundle>) {
        source.withLockUnchecked { $0.buffer = buffer }
        guard screen == nil,
              let window = NSApp?.windows.first(where: { $0.isVisible && $0.contentView != nil }),
              let view = window.contentView else { return }
        view.wantsLayer = true
        guard let host = view.layer else { return }

        let created = Screen()
        // The content view runs under the title bar; stay below it.
        let titleBarHeight = max(0, view.bounds.height - window.contentLayoutRect.height)
        created.picture.frame = CGRect(x: 0, y: view.isFlipped ? titleBarHeight : 0,
                                       width: host.bounds.width,
                                       height: host.bounds.height - titleBarHeight)
        created.picture.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        created.picture.zPosition = 1000
        created.picture.backgroundColor = CGColor(gray: 0, alpha: 1)
        created.picture.contentsGravity = .resizeAspect
        created.picture.magnificationFilter = .nearest
        let captionHeight: CGFloat = 40
        created.caption.frame = CGRect(x: 0, y: view.isFlipped ? 0 : created.picture.bounds.height - captionHeight,
                                       width: host.bounds.width, height: captionHeight)
        created.caption.autoresizingMask = view.isFlipped
            ? [.layerWidthSizable] : [.layerWidthSizable, .layerMinYMargin]
        created.caption.backgroundColor = CGColor(gray: 0, alpha: 0.7)
        created.caption.truncationMode = .middle
        created.caption.fontSize = 14
        created.caption.contentsScale = window.backingScaleFactor
        created.picture.addSublayer(created.caption)
        host.addSublayer(created.picture)
        CATransaction.flush()
        screen = created

        // Below the tests' priority: some have wall-clock limits.
        let drawing = Thread { drawForever(on: created) }
        drawing.qualityOfService = .utility
        drawing.start()
    }

    private static func drawForever(on screen: Screen) {
        var drawn: (buffer: ObjectIdentifier, publishedAt: Double)?
        var shownName = ""
        var state = ""
        while true {
            Thread.sleep(forTimeInterval: 1.0 / 20)
            autoreleasepool {
                let (buffer, testName) = source.withLockUnchecked { ($0.buffer, $0.testName) }
                var image: CGImage?
                if let buffer {
                    let published = buffer.readPublished()
                    let key = (buffer: ObjectIdentifier(buffer), publishedAt: published.publishedAt)
                    if drawn.map({ $0 != key }) ?? true {
                        drawn = key
                        image = self.image(of: published.value)
                        if image != nil {
                            let bundle = published.value
                            state = "seed \(bundle.seed)  level \(bundle.level)  tick \(bundle.tick)"
                        }
                    }
                }
                let isNewTest = testName != shownName
                guard isNewTest || image != nil else { return }
                if isNewTest {
                    shownName = testName
                    if image == nil { state = "no world yet" }
                }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                if isNewTest || image != nil { screen.picture.contents = image }
                screen.caption.string = "\(shownName)\n\(state)"
                CATransaction.commit()
                CATransaction.flush()
            }
        }
    }

    /// The cells around the camera, or nil for a bundle without a world.
    private static func image(of bundle: SnapshotBundle) -> CGImage? {
        guard bundle.snapshot.chunks.allCount > 0 else { return nil }
        let center = bundle.renderFrame.map {
            CellPosition(x: Int($0.camera.targetCenter.x), y: Int($0.camera.targetCenter.y))
        } ?? bundle.character.position
        guard let viewport = FixtureViewport(drawableWidth: 16, drawableHeight: 9, center: center,
                                             longEdgeCells: 320, worldBounds: bundle.worldBounds)
        else { return nil }
        var pixels = FixturePixels.rasterize(snapshot: bundle.snapshot, viewport: viewport,
                                             frame: bundle.tick).pixels
        for creature in bundle.creatures {
            markCreature(creature, in: &pixels, viewport: viewport)
        }
        markCharacter(bundle.character, in: &pixels, viewport: viewport)
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: viewport.columns, height: viewport.rows, bitsPerComponent: 8,
                       bitsPerPixel: 32, bytesPerRow: viewport.columns * 4,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// A creature as its body cells in the color of its kind: compositing the
    /// figures needs a four times larger image, which a Debug build draws too slowly.
    private static func markCreature(_ creature: Creature, in pixels: inout [UInt8], viewport: FixtureViewport) {
        let color = FixturePixels.creatureColor(kind: creature.kind)
        let bytes = [UInt8(truncatingIfNeeded: color), UInt8(truncatingIfNeeded: color >> 8),
                     UInt8(truncatingIfNeeded: color >> 16), 255]
        for cell in creature.bodyCells {
            let x = cell.x - viewport.center.x + viewport.columns / 2
            let y = viewport.rows / 2 - 1 - cell.y + viewport.center.y
            guard (0..<viewport.columns).contains(x), (0..<viewport.rows).contains(y) else { continue }
            let offset = (y * viewport.columns + x) * 4
            pixels.replaceSubrange(offset..<(offset + 4), with: bytes)
        }
    }

    /// The character as a solid magenta body box, for the same reason.
    private static func markCharacter(_ character: FixtureCharacter, in pixels: inout [UInt8],
                                      viewport: FixtureViewport) {
        let left = character.position.x - viewport.center.x + viewport.columns / 2
        let bottom = viewport.rows / 2 - 1 - character.position.y + viewport.center.y
        for y in (bottom - FixtureCharacter.height + 1)...bottom where (0..<viewport.rows).contains(y) {
            for x in left..<(left + FixtureCharacter.width) where (0..<viewport.columns).contains(x) {
                let offset = (y * viewport.columns + x) * 4
                pixels.replaceSubrange(offset..<(offset + 4), with: [255, 0, 255, 255])
            }
        }
    }
}
#endif
