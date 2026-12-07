#if os(macOS)
import AppKit
import GamePersistence
import Metal
import XCTest
@testable import Noirpx

/// The windowless host on the real title screen: offscreen frames, synthesized
/// input, HUD element geometry, and isolation. The frame timer stays stopped,
/// so `step` draws every frame these tests see.
@MainActor
final class HeadlessHostTests: XCTestCase {
    private var directory: URL!
    private var host: HeadlessHost!
    private var session: HeadlessSession!
    private var previousSaveDirectory: String?

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("headless-tests-\(UUID().uuidString)", isDirectory: true)
        previousSaveDirectory = ProcessInfo.processInfo.environment[SaveStore.directoryEnvironmentKey]
        SaveStore.setSharedForTesting(SaveStore(directory: directory.appendingPathComponent("test-saves")))
    }

    override func tearDown() async throws {
        host?.shutdown()
        session = nil
        host = nil
        SaveStore.setSharedForTesting(nil)
        if let previousSaveDirectory {
            setenv(SaveStore.directoryEnvironmentKey, previousSaveDirectory, 1)
        } else {
            unsetenv(SaveStore.directoryEnvironmentKey)
        }
        try? FileManager.default.removeItem(at: directory)
    }

    private func startOnTitle() async throws {
        var options = HeadlessOptions(outputDirectory: directory, mode: .serve(idleTimeoutSeconds: 60))
        options.scale = 1
        let trace = try HeadlessSession.claimTrace(in: directory)
        host = try HeadlessHost(options: options)
        session = HeadlessSession(host: host, trace: trace)
        await host.step(frames: HeadlessHost.titleSettleFrames)
        XCTAssertEqual(host.model.appScreen, .title)
    }

    private func bytes(of texture: MTLTexture) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: texture.width * texture.height * 4)
        bytes.withUnsafeMutableBytes { buffer in
            texture.getBytes(buffer.baseAddress!, bytesPerRow: texture.width * 4,
                             from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
        }
        return bytes
    }

    @discardableResult
    private func run(_ line: String, file: StaticString = #filePath, lineNumber: UInt = #line) async -> HeadlessReply {
        let reply = await session.execute(line)
        XCTAssertTrue(reply.ok, "\(line): \(reply.json)", file: file, line: lineNumber)
        return reply
    }

    func testTitleSnapshotIsNonBlankAndUnchangedAcrossSkippedFrames() async throws {
        try await startOnTitle()
        let image = try await host.snapshot()
        XCTAssertEqual(image.width, HeadlessOptions.defaultWidth)
        XCTAssertEqual(image.height, HeadlessOptions.defaultHeight)
        let first = bytes(of: try host.completedFrame())
        let colors = Set(stride(from: 0, to: first.count, by: 4).map { index in
            UInt32(first[index]) | UInt32(first[index + 1]) << 8 | UInt32(first[index + 2]) << 16
        })
        XCTAssertGreaterThan(colors.count, 2, "the title frame is blank")

        var targetsRequested = 0
        let provider = host.renderer.frameTargetProvider
        host.renderer.frameTargetProvider = { view in
            targetsRequested += 1
            return provider(view)
        }
        let before = host.frameCount
        await host.step(frames: 5)
        XCTAssertEqual(host.frameCount, before + 5)
        XCTAssertEqual(targetsRequested, 0, "unchanged menu frames are skipped")
        XCTAssertEqual(bytes(of: try host.completedFrame()), first)
    }

    func testDrawableAndOffscreenRendersOfTheTitleAreByteEqual() async throws {
        try await startOnTitle()
        let offscreen = try host.completedFrame()
        let expected = bytes(of: offscreen)

        let view = host.view
        view.framebufferOnly = false
        let device = try XCTUnwrap(view.device)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: offscreen.width, height: offscreen.height, mipmapped: false
        )
        descriptor.storageMode = device.hasUnifiedMemory ? .shared : .managed
        let copy = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        // An unchanged menu is not redrawn, so draw one at another size, then
        // switch to the drawable and change the size back.
        host.resize(width: HeadlessOptions.defaultWidth + 2, height: HeadlessOptions.defaultHeight)
        await host.step(frames: 1)
        var drawn: MTLCommandBuffer?
        host.renderer.frameTargetProvider = { view in
            guard let target = MetalRenderer.drawableTarget(in: view),
                  target.texture.width == copy.width, target.texture.height == copy.height else { return nil }
            return FrameTarget(texture: target.texture, finish: { commandBuffer in
                if let blit = commandBuffer.makeBlitCommandEncoder() {
                    blit.copy(from: target.texture, to: copy)
                    if copy.storageMode == .managed { blit.synchronize(resource: copy) }
                    blit.endEncoding()
                }
                target.finish(commandBuffer)
                drawn = commandBuffer
            })
        }
        host.resize(width: HeadlessOptions.defaultWidth, height: HeadlessOptions.defaultHeight)
        await host.step(frames: 1)

        let commandBuffer = try XCTUnwrap(drawn, "no frame reached the view's drawable")
        commandBuffer.waitUntilCompleted()
        XCTAssertNil(commandBuffer.error)
        let actual = bytes(of: copy)
        let differing = zip(actual, expected).reduce(0) { $0 + ($1.0 == $1.1 ? 0 : 1) }
        XCTAssertEqual(differing, 0, "bytes differ between the drawable and the offscreen render")
    }

    func testSynthesizedClickAndEscapeChangeModelState() async throws {
        try await startOnTitle()
        XCTAssertFalse(host.model.seedEntryOpen)
        await run("click-tag titleNewRun")
        XCTAssertTrue(host.model.seedEntryOpen)
        await run("key escape")
        XCTAssertFalse(host.model.seedEntryOpen)
    }

    func testHeadlessAudioNeverStartsTheOutputEngine() async throws {
        try await startOnTitle()
        host.audioEngine.play(.ambientBed(biome: "Surface", tick: 1))
        host.audioEngine.drainPendingForTesting()
        XCTAssertFalse(host.audioEngine.isEngineRunningForTesting)
    }

    func testChangingSettingsWritesNothingToUserDefaults() async throws {
        let domain = try XCTUnwrap(Bundle.main.bundleIdentifier)
        func gameDefaults() -> NSDictionary {
            let all = UserDefaults.standard.persistentDomain(forName: domain) ?? [:]
            // AppKit stores its own window state under NS-prefixed keys.
            return all.filter { !$0.key.hasPrefix("NS") && !$0.key.hasPrefix("Apple") } as NSDictionary
        }
        let before = gameDefaults()
        try await startOnTitle()
        let muted = host.model.isMuted
        let highContrast = host.model.settingsStore.highContrast
        await run("click-tag titleSettings")
        await run("click-tag settingsToggleMute")
        await run("click-tag settingsTab:accessibility")
        let toggle = try XCTUnwrap(session.clickableElements().first {
            $0.tag.jsonString == "setHighContrast:\(highContrast ? 0 : 1)"
        })
        await run("click-tag \(toggle.tag.jsonString)")
        XCTAssertNotEqual(host.model.isMuted, muted)
        XCTAssertNotEqual(host.model.settingsStore.highContrast, highContrast)
        XCTAssertEqual(gameDefaults(), before)
    }

    func testUIRectsRoundTripThroughHitTest() async throws {
        try await startOnTitle()
        for screen in ["title", "seed entry"] {
            if screen == "seed entry" { await run("click-tag titleNewRun") }
            let reply = await run("ui")
            let elements = try XCTUnwrap(reply.fields["elements"] as? [[String: Any]])
            XCTAssertFalse(elements.isEmpty, screen)
            for element in elements {
                let tag = try XCTUnwrap(element["tag"] as? String)
                let rect = try XCTUnwrap(element["rect"] as? [String: Any])
                let x = try XCTUnwrap(rect["x"] as? Double), y = try XCTUnwrap(rect["y"] as? Double)
                let width = try XCTUnwrap(rect["width"] as? Double)
                let height = try XCTUnwrap(rect["height"] as? Double)
                // Scale 1, so capture pixels are the view's points.
                let hit = host.renderer.hitTest(x: Int(x + width / 2), y: Int(y + height / 2), view: host.view)
                XCTAssertEqual(hit?.jsonString, tag, "\(screen): \(tag)")
            }
        }
    }

    func testCaptureRecordsItsFrameAndNeverOverwrites() async throws {
        try await startOnTitle()
        await run("capture title")
        let again = await session.execute("capture title")
        XCTAssertEqual(again.status, 1)
        let unknown = await session.execute("bogus")
        XCTAssertEqual(unknown.status, 64)
        let data = try Data(contentsOf: directory.appendingPathComponent("manifest.json"))
        let manifest = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let captures = try XCTUnwrap(manifest["captures"] as? [[String: Any]])
        XCTAssertEqual(captures.map { $0["file"] as? String }, ["title.png"])
        XCTAssertEqual(captures.first?["appScreen"] as? String, "title")
    }
}
#endif
