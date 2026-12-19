#if os(macOS)
import AppKit
import GamePersistence
import GamePresentation
import Metal
import SimulationCore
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

    private func startOnTitle(streamedRun: String? = nil,
                              readFootprint: (() throws -> MemoryFootprint)? = nil) async throws {
        var options = HeadlessOptions(outputDirectory: directory, mode: .serve(idleTimeoutSeconds: 60))
        options.scale = 1
        options.streamedRun = streamedRun
        let trace = try HeadlessSession.claimTrace(in: directory)
        host = try HeadlessHost(options: options)
        if let readFootprint {
            session = HeadlessSession(host: host, trace: trace, readFootprint: readFootprint)
        } else {
            session = HeadlessSession(host: host, trace: trace)
        }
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
        await commandBuffer.completed()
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

    /// Opens Settings and returns the Master, SFX and Music slider regions, in
    /// capture pixels (view points at scale 1).
    private func openVolumeSliders() async throws -> [HeadlessElement] {
        try await startOnTitle()
        await run("click-tag titleSettings")
        return try volumeSliders()
    }

    private func volumeSliders() throws -> [HeadlessElement] {
        let sliders = session.clickableElements().filter { $0.tag.isSliderDrag }
        XCTAssertEqual(sliders.count, 3)
        return try XCTUnwrap(sliders.count == 3 ? sliders : nil)
    }

    private var volumes: [Float] {
        [host.model.masterVolume, host.model.sfxVolume, host.model.musicVolume]
    }

    func testClickingASliderSetsItsVolumeFromThePosition() async throws {
        let sliders = try await openVolumeSliders()
        for (index, slider) in sliders.enumerated() {
            let geometry: (trackW: Int, thumbSize: Int)
            switch slider.tag {
            case let .adjustMasterVolume(_, _, trackW, _, thumbSize, _),
                 let .adjustSfxVolume(_, _, trackW, _, thumbSize, _),
                 let .adjustMusicVolume(_, _, trackW, _, thumbSize, _):
                geometry = (trackW, thumbSize)
            default:
                return XCTFail("not a slider: \(slider.tag.jsonString)")
            }
            let pointsPerPixel = slider.rect.width / Double(geometry.trackW)
            for percent in [0, 25, 50, 75, 100] {
                var expected = volumes
                expected[index] = Float(percent) / 100
                let travel = Double(geometry.thumbSize / 2)
                    + Double(percent) / 100 * Double(geometry.trackW - geometry.thumbSize)
                let x = slider.rect.minX + travel * pointsPerPixel
                host.mouseDown(x: x, y: slider.center.y)
                host.mouseUp(x: x, y: slider.center.y)
                await host.step(frames: 1)
                for (actual, wanted) in zip(volumes, expected) {
                    XCTAssertEqual(actual, wanted, accuracy: 0.02, "slider \(index) at \(percent)%")
                }
            }
        }
    }

    func testASliderDragDrivesOnlyThatSliderWhereverItGoes() async throws {
        let sliders = try await openVolumeSliders()
        let mute = try XCTUnwrap(session.clickableElements().first { $0.tag == .settingsToggleMute })
        let untouched = Array(volumes.dropFirst())
        let muted = host.model.isMuted

        host.mouseDown(x: sliders[0].center.x, y: sliders[0].center.y)
        XCTAssertEqual(host.model.masterVolume, 0.5, accuracy: 0.02)
        func drag(x: Double, y: Double) async -> Float {
            host.mouseDrag(x: x, y: y)
            await host.step(frames: 1)
            XCTAssertEqual(Array(volumes.dropFirst()), untouched)
            XCTAssertEqual(host.model.isMuted, muted)
            return host.model.masterVolume
        }

        let overSfxStart = await drag(x: sliders[1].rect.minX, y: sliders[1].center.y)
        XCTAssertEqual(overSfxStart, 0)
        let overSfxEnd = await drag(x: sliders[1].rect.maxX, y: sliders[1].center.y)
        XCTAssertEqual(overSfxEnd, 1)
        let onOwnRow = await drag(x: mute.center.x, y: sliders[0].center.y)
        _ = await drag(x: sliders[0].rect.maxX, y: sliders[0].center.y)
        let overMute = await drag(x: mute.center.x, y: mute.center.y)
        XCTAssertEqual(overMute, onOwnRow, "only x drives a captured slider")
        let pastLeftEdge = await drag(x: -500, y: -500)
        XCTAssertEqual(pastLeftEdge, 0)
        let farRight = Double(HeadlessOptions.defaultWidth + 500)
        let pastRightEdge = await drag(x: farRight, y: Double(HeadlessOptions.defaultHeight + 500))
        XCTAssertEqual(pastRightEdge, 1)
        host.mouseUp(x: mute.center.x, y: mute.center.y)
        XCTAssertEqual(host.model.masterVolume, 1)
        XCTAssertEqual(host.model.isMuted, muted)
    }

    func testSlidersStayClickableByNameAtAnyVolume() async throws {
        let namesAtFullVolume = try await openVolumeSliders().map(\.tag.jsonString)
        for percent in [0, 20, 53] {
            host.model.masterVolume = Float(percent) / 100
            host.model.sfxVolume = Float(percent) / 100
            host.model.musicVolume = Float(percent) / 100
            await host.step(frames: HeadlessSession.settleFrames)
            for slider in try volumeSliders() {
                XCTAssertTrue(slider.tag.jsonString.hasSuffix(",\(percent)"), slider.tag.jsonString)
            }
        }
        for name in namesAtFullVolume {
            await run("click-tag \(name)")
        }
        for volume in volumes {
            XCTAssertEqual(volume, 0.5, accuracy: 0.02)
        }
    }

    /// A tag's JSON without a slider's trailing percentage, which the hit
    /// position sets and so differs from the drawn value away from that spot.
    private func withoutSliderPercent(_ tag: String) -> String {
        guard tag.hasPrefix("adjust"), let comma = tag.lastIndex(of: ",") else { return tag }
        return String(tag[..<comma])
    }

    func testAudioTabRectsRoundTripThroughHitTestAwayFromHalfVolume() async throws {
        try await startOnTitle()
        await run("click-tag titleSettings")
        host.model.masterVolume = 0.1
        host.model.sfxVolume = 0.8
        host.model.musicVolume = 0.95
        await host.step(frames: HeadlessSession.settleFrames)

        let reply = await run("ui")
        let elements = try XCTUnwrap(reply.fields["elements"] as? [[String: Any]])
        var sliderPercents: [String] = []
        for element in elements {
            let tag = try XCTUnwrap(element["tag"] as? String)
            let rect = try XCTUnwrap(element["rect"] as? [String: Any])
            let x = try XCTUnwrap(rect["x"] as? Double), y = try XCTUnwrap(rect["y"] as? Double)
            let width = try XCTUnwrap(rect["width"] as? Double)
            let height = try XCTUnwrap(rect["height"] as? Double)
            // Scale 1, so capture pixels are the view's points.
            let hit = try XCTUnwrap(host.renderer.hitTest(x: Int(x + width / 2), y: Int(y + height / 2),
                                                          view: host.view), tag)
            XCTAssertEqual(withoutSliderPercent(hit.jsonString), withoutSliderPercent(tag))
            if hit.isSliderDrag {
                sliderPercents.append(String(tag.split(separator: ",").last ?? ""))
            }
        }
        XCTAssertEqual(sliderPercents, ["10", "80", "95"], "each slider is listed with its own value")
    }

    func testDraggingTheSfxAndMusicSlidersDrivesOnlyThatSlider() async throws {
        try await startOnTitle()
        await run("click-tag titleSettings")
        host.model.masterVolume = 0.3
        host.model.sfxVolume = 0.3
        host.model.musicVolume = 0.3
        await host.step(frames: HeadlessSession.settleFrames)
        let sliders = try volumeSliders()
        let mute = try XCTUnwrap(session.clickableElements().first { $0.tag == .settingsToggleMute })
        let muted = host.model.isMuted

        for index in [1, 2] {
            var expected = volumes
            func assertVolumes(_ percent: Float, _ step: String) {
                expected[index] = percent
                for (actual, wanted) in zip(volumes, expected) {
                    XCTAssertEqual(actual, wanted, accuracy: 0.02, "slider \(index): \(step)")
                }
                XCTAssertEqual(host.model.isMuted, muted, "slider \(index): \(step)")
            }
            let slider = sliders[index]
            host.mouseDown(x: slider.center.x, y: slider.center.y)
            assertVolumes(0.5, "press")
            host.mouseDrag(x: -500, y: sliders[0].center.y)
            await host.step(frames: 1)
            assertVolumes(0, "past the left edge, over the Master row")
            host.mouseDrag(x: Double(HeadlessOptions.defaultWidth + 500), y: mute.center.y)
            await host.step(frames: 1)
            assertVolumes(1, "past the right edge, over the mute row")
            host.mouseDrag(x: slider.center.x, y: mute.center.y)
            await host.step(frames: 1)
            assertVolumes(0.5, "back over the middle of the track")
            host.mouseUp(x: mute.center.x, y: mute.center.y)
            await host.step(frames: 1)
            assertVolumes(0.5, "release over mute")
        }
    }

    func testASliderDragFromThePauseMenuSettingsNeverPaints() async throws {
        try await startOnTitle()
        for line in ["click-tag titleNewRun", "click-tag titleSeedDigit:4", "click-tag titleSeedDigit:2",
                     "click-tag titleSeedStart", "until loaded", "key escape",
                     "click-tag pauseSettings"] {
            await run(line)
        }
        XCTAssertEqual(host.model.appScreen, .settings)
        let master = try volumeSliders()[0]
        // Left of the settings panel's controls, where the run shows the world.
        let worldX = Double(HeadlessOptions.defaultWidth) * 0.05
        let worldY = Double(HeadlessOptions.defaultHeight) * 0.5

        var paintCalls = 0
        // SwiftUI reassigns the callbacks on a view update, so spy anew right
        // before each synchronous event.
        func spyOnPaint() {
            host.view.onPaintStroke = { _, _ in paintCalls += 1 }
            host.view.onPaintHeld = { _, _ in paintCalls += 1 }
        }
        spyOnPaint()
        host.mouseDown(x: master.center.x, y: master.center.y)
        for (x, percent) in [(worldX, Float(0)), (Double(HeadlessOptions.defaultWidth) - worldX, 1), (worldX, 0)] {
            spyOnPaint()
            host.mouseDrag(x: x, y: worldY)
            XCTAssertEqual(host.model.masterVolume, percent, accuracy: 0.02, "the drag stays on the slider")
            await host.step(frames: 1)
        }
        spyOnPaint()
        host.mouseUp(x: worldX, y: worldY)
        XCTAssertEqual(paintCalls, 0)
        XCTAssertEqual(host.model.appScreen, .settings, "releasing over the scrim closes nothing")

        // The same spies do see a press on the world once the run is resumed.
        host.model.closeSettings()
        await run("key escape")
        XCTAssertEqual(host.model.appScreen, .playing)
        spyOnPaint()
        host.mouseDown(x: worldX, y: worldY)
        spyOnPaint()
        host.mouseUp(x: worldX, y: worldY)
        XCTAssertGreaterThan(paintCalls, 0)
    }

    func testStateReportsPositiveCurrentAndPeakFootprint() async throws {
        try await startOnTitle()
        let reply = await run("state")
        let current = try XCTUnwrap(reply.fields["footprintBytes"] as? Int)
        let peak = try XCTUnwrap(reply.fields["footprintPeakBytes"] as? Int)
        XCTAssertGreaterThan(current, 0)
        XCTAssertGreaterThanOrEqual(peak, current)
    }

    func testStateFailsWhenTheFootprintCannotBeRead() async throws {
        try await startOnTitle { throw MemoryFootprint.ReadError.kernel(KERN_FAILURE) }
        let reply = await session.execute("state")
        XCTAssertFalse(reply.ok)
        let message = try XCTUnwrap(reply.fields["error"] as? String)
        XCTAssertTrue(message.contains("memory footprint"), message)
        XCTAssertTrue(message.contains("TASK_VM_INFO"), message)
    }

    private func workerTiming() async throws -> [String: Int] {
        let reply = await run("state")
        let timing = try XCTUnwrap(reply.fields["workerTiming"] as? [String: Any])
        return try timing.mapValues { try XCTUnwrap($0 as? Int) }
    }

    func testStateReportsEmptyWorkerTimingWindowsOnTheTitle() async throws {
        try await startOnTitle()
        let timing = try await workerTiming()
        XCTAssertEqual(timing["tickWindowSamples"], 0)
        XCTAssertEqual(timing["publishWindowSamples"], 0)
    }

    func testStateReportsWorkerTimingPercentilesOfARun() async throws {
        try await startRun()
        let deadline = Date().addingTimeInterval(60)
        var timing = try await workerTiming()
        while timing["tickWindowSamples"] == 0, Date() < deadline {
            await run("frames 30")
            timing = try await workerTiming()
        }
        let tickSamples = try XCTUnwrap(timing["tickWindowSamples"])
        let publishSamples = try XCTUnwrap(timing["publishWindowSamples"])
        XCTAssertGreaterThan(tickSamples, 0, "the run published ticks within the deadline")
        XCTAssertGreaterThanOrEqual(publishSamples, tickSamples)
        XCTAssertLessThanOrEqual(tickSamples, 600)
        XCTAssertLessThanOrEqual(publishSamples, 600)
        XCTAssertLessThanOrEqual(try XCTUnwrap(timing["tickP50Us"]), try XCTUnwrap(timing["tickP95Us"]))
        XCTAssertLessThanOrEqual(try XCTUnwrap(timing["publishP50Us"]), try XCTUnwrap(timing["publishP95Us"]))
    }

    /// `SnapshotBundle.empty` with the fields `DigToExitWatch` reads set.
    private func watchedBundle(generation: UInt64, level: Int = 1,
                               sanctuaryState: SanctuaryState = .notInSanctuary,
                               outcome: CaveRun.Outcome = .playing,
                               causeOfDeath: CaveRun.DamageCause? = nil) -> SnapshotBundle {
        let empty = SnapshotBundle.empty
        return SnapshotBundle(
            snapshot: empty.snapshot, character: empty.character, creatures: [], flask: empty.flask,
            health: empty.health, maxHealth: empty.maxHealth, levitationEnergy: empty.levitationEnergy,
            runGold: 0, runKills: 0, level: level, biomeName: empty.biomeName,
            sanctuaryState: sanctuaryState, activePerks: [], activeWand: empty.activeWand,
            secondaryWand: nil, mana: 0, maxMana: 0, isCasting: false, isLevelComplete: false,
            tick: 0, outcome: outcome, causeOfDeath: causeOfDeath, worldBounds: nil, worldSize: (0, 0),
            worldSpawnY: 0, worldSpawn: empty.worldSpawn,
            totalSteps: 0, simulatedToWallRatio: 1,
            seed: 0, runModifiers: .none, renderFrame: nil, runGeneration: generation)
    }

    func testDigToExitWatchVerdicts() {
        let start = watchedBundle(generation: 3)
        let watch = DigToExitWatch(start: start)
        let shop = SanctuaryShopInventory(spellOffers: [], wandOffer: nil, generationSeed: 7)

        XCTAssertEqual(watch.verdict(start), .falling)
        XCTAssertEqual(watch.verdict(watchedBundle(generation: 3, level: 2)), .falling,
                       "the same generation is the same run, whatever else it shows")
        XCTAssertEqual(watch.verdict(watchedBundle(generation: 4)), .replaced,
                       "a restart: a new generation, level 1, playing, not in the sanctuary")
        XCTAssertEqual(watch.verdict(watchedBundle(
            generation: 4, level: 1, sanctuaryState: .inSanctuary(SanctuaryVisit(
                level: 2, shopInventory: shop, enteredAtTick: 9, perkChoice: .empty)))),
            .arrived)
        XCTAssertEqual(watch.verdict(watchedBundle(generation: 4, level: 2)), .arrived,
                       "a world without a sanctuary goes straight to the next level")
        XCTAssertEqual(watch.verdict(watchedBundle(generation: 3, outcome: .died, causeOfDeath: .fallDamage)),
                       .died("fallDamage"))
        XCTAssertEqual(watch.verdict(watchedBundle(generation: 4, outcome: .died, causeOfDeath: .lava)),
                       .died("lava"), "a death is never read as a replaced run or an arrival")
        XCTAssertEqual(watch.verdict(watchedBundle(generation: 3, outcome: .died)), .died("unknown"))
    }

    func testDigToExitBlocksUntilTheSanctuary() async throws {
        try await startRun()
        XCTAssertEqual(host.model.sanctuaryState, .notInSanctuary)
        let reply = await run("dig-to-exit")
        XCTAssertNotNil(reply.fields["elapsedMs"] as? Int)
        guard case .inSanctuary = host.model.sanctuaryState else {
            return XCTFail("dig-to-exit returned outside the sanctuary: \(host.model.sanctuaryState)")
        }
        let state = await run("state")
        XCTAssertEqual(state.fields["screen"] as? String, "playing")
        XCTAssertEqual(state.fields["health"] as? Int, host.model.currentBundle?.maxHealth)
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

    private final class InputSpy {
        var cast: [Bool] = []
        var aims = 0
        var tags: [DisplayActionTag] = []
    }

    /// SwiftUI reassigns the callbacks on a view update, so install the spy
    /// anew right before each synchronous event.
    private func install(_ spy: InputSpy) {
        host.view.onCastHeld = { spy.cast.append($0) }
        host.view.onAim = { _ in spy.aims += 1 }
        host.view.onActionTag = { spy.tags.append($0) }
    }

    private func startRun() async throws {
        try await startOnTitle()
        for line in ["click-tag titleNewRun", "click-tag titleSeedDigit:4", "click-tag titleSeedDigit:2",
                     "click-tag titleSeedStart", "until loaded"] {
            await run(line)
        }
        XCTAssertEqual(host.model.appScreen, .playing)
    }

    /// A run with the material picker open: the Erase control's centre, and a
    /// point left of the picker where the run shows the world.
    private func openPickerOnARun() async throws -> (erase: CGPoint, world: CGPoint) {
        try await startRun()
        await run("key q")
        await host.step(frames: HeadlessSession.settleFrames)
        XCTAssertTrue(host.model.materialPickerOpen)
        XCTAssertNotEqual(host.model.selectedMaterial, .empty, "a left click on Erase would change it")
        let erase = try XCTUnwrap(session.clickableElements().first { $0.tag == .selectErase })
        let world = CGPoint(x: Double(HeadlessOptions.defaultWidth) * 0.05,
                            y: Double(HeadlessOptions.defaultHeight) * 0.5)
        XCTAssertNil(host.renderer.hitTest(x: Int(world.x), y: Int(world.y), view: host.view))
        return (erase.center, world)
    }

    func testARightClickOnAHudControlDuringARunNeverCastsButOnTheWorldItDoes() async throws {
        let (erase, world) = try await openPickerOnARun()
        let screen = host.model.appScreen
        let material = host.model.selectedMaterial
        let explosion = host.model.explosionBrushSelected
        let before = volumes

        let onHud = InputSpy()
        install(onHud)
        host.mouseDown(.right, x: erase.x, y: erase.y)
        install(onHud)
        host.mouseUp(.right, x: erase.x, y: erase.y)
        XCTAssertEqual(onHud.cast, [])
        XCTAssertEqual(onHud.aims, 0)
        XCTAssertEqual(onHud.tags, [])
        XCTAssertEqual(host.model.appScreen, screen)
        XCTAssertEqual(host.model.selectedMaterial, material)
        XCTAssertTrue(host.model.materialPickerOpen)
        XCTAssertEqual(host.model.explosionBrushSelected, explosion)
        XCTAssertEqual(volumes, before)

        let onWorld = InputSpy()
        install(onWorld)
        host.mouseDown(.right, x: world.x, y: world.y)
        install(onWorld)
        host.mouseUp(.right, x: world.x, y: world.y)
        XCTAssertEqual(onWorld.cast, [true, false])
        XCTAssertEqual(onWorld.aims, 1)
        XCTAssertEqual(onWorld.tags, [])
    }

    func testARightPressBelongsToWhereItBeganWhereverItIsReleased() async throws {
        let (erase, world) = try await openPickerOnARun()
        let material = host.model.selectedMaterial

        let fromHud = InputSpy()
        install(fromHud)
        host.mouseDown(.right, x: erase.x, y: erase.y)
        install(fromHud)
        host.mouseDrag(.right, x: world.x, y: world.y)
        install(fromHud)
        host.mouseUp(.right, x: world.x, y: world.y)
        XCTAssertEqual(fromHud.cast, [])
        XCTAssertEqual(fromHud.aims, 0)
        XCTAssertEqual(fromHud.tags, [])

        let fromWorld = InputSpy()
        install(fromWorld)
        host.mouseDown(.right, x: world.x, y: world.y)
        install(fromWorld)
        host.mouseDrag(.right, x: erase.x, y: erase.y)
        install(fromWorld)
        host.mouseUp(.right, x: erase.x, y: erase.y)
        XCTAssertEqual(fromWorld.cast, [true, false], "release over the HUD still ends the cast")
        XCTAssertEqual(fromWorld.aims, 2)
        XCTAssertEqual(fromWorld.tags, [])
        XCTAssertEqual(host.model.selectedMaterial, material)
    }

    func testARightDragOnAPauseMenuSettingsSliderChangesNoVolumeAndNeverCasts() async throws {
        try await startRun()
        for line in ["key escape", "click-tag pauseSettings"] {
            await run(line)
        }
        XCTAssertEqual(host.model.appScreen, .settings)
        let master = try volumeSliders()[0]
        let before = volumes
        let muted = host.model.isMuted

        let spy = InputSpy()
        install(spy)
        host.mouseDown(.right, x: master.center.x, y: master.center.y)
        for x in [master.rect.maxX, master.rect.minX] {
            await host.step(frames: 1)
            install(spy)
            host.mouseDrag(.right, x: x, y: master.center.y)
        }
        await host.step(frames: 1)
        install(spy)
        host.mouseUp(.right, x: master.center.x, y: master.center.y)
        XCTAssertEqual(volumes, before)
        XCTAssertEqual(host.model.isMuted, muted)
        XCTAssertEqual(spy.cast, [])
        XCTAssertEqual(spy.aims, 0)
        XCTAssertEqual(spy.tags, [])
        XCTAssertEqual(host.model.appScreen, .settings)
    }

    // MARK: brush outline

    /// The `cave-run` route up to its capture: a settled run from seed 42.
    private func startCaveRun() async throws {
        try await startOnTitle()
        let route = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("scripts/headless-states/cave-run.script")
        for line in try String(contentsOf: route, encoding: .utf8).split(separator: "\n").map(String.init)
        where !HeadlessCommand.isIgnorable(line) && !line.hasPrefix("capture ") {
            await run(line)
        }
        await host.step(frames: 2)
    }

    private var viewCentre: CGPoint {
        CGPoint(x: HeadlessOptions.defaultWidth / 2, y: HeadlessOptions.defaultHeight / 2)
    }

    /// The HUD list of the model's current state.
    private func hudItems() throws -> [DisplayItem] {
        let state = try XCTUnwrap(host.model.displayState)
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: state.viewportWidth,
                                             destinationHeight: state.viewportHeight))
        var ui = GameUI.standard(canvas: canvas)
        return ui.displayList(state: state).items
    }

    private func isOutlineEdge(_ item: DisplayItem) -> Bool {
        if case .fillRect(_, let color) = item { return color == BrushOutline.edgeColor }
        return false
    }

    private func drawsOutline() throws -> Bool {
        try hudItems().contains(where: isOutlineEdge)
    }

    /// The pointer of the last frame sits at `point`, mapped to the cell the
    /// view itself maps it to.
    private func assertBrushPointer(at point: CGPoint, file: StaticString = #filePath,
                                    line: UInt = #line) throws -> BrushPointer {
        let location = try XCTUnwrap(host.view.pointerLocation, file: file, line: line)
        XCTAssertEqual(location.x, point.x, accuracy: 0.001, file: file, line: line)
        XCTAssertEqual(location.y, point.y, accuracy: 0.001, file: file, line: line)
        let pointer = try XCTUnwrap(host.model.displayState?.brushPointer, file: file, line: line)
        XCTAssertEqual(pointer.sample.pointerCell, host.view.cell(atX: point.x, y: point.y), file: file, line: line)
        return pointer
    }

    func testMoveDrivesBrushPointer() async throws {
        try await startCaveRun()
        host.mouseMove(x: viewCentre.x, y: viewCentre.y)
        await host.step(frames: 1)
        let sample = try assertBrushPointer(at: viewCentre).sample

        let state = try XCTUnwrap(host.model.displayState)
        let x = BrushOutline.canvasSpanX(cellX: sample.pointerCell.x, viewCenter: sample.viewCenter,
                                         columns: sample.columns, width: state.viewportWidth)
        let y = BrushOutline.canvasSpanY(cellY: sample.pointerCell.y, viewCenter: sample.viewCenter,
                                         rows: sample.rows, height: state.viewportHeight)
        XCTAssertTrue((x.lowerBound - 1...x.upperBound).contains(sample.canvasX), "\(x) \(sample)")
        XCTAssertTrue((y.lowerBound - 1...y.upperBound).contains(sample.canvasY), "\(y) \(sample)")

        let items = try hudItems()
        let outline = items.prefix {
            if case .fillRect = $0 { return true }
            return false
        }
        XCTAssertTrue(items.contains(where: isOutlineEdge))
        XCTAssertEqual(outline.filter(isOutlineEdge).count, items.filter(isOutlineEdge).count,
                       "the outline is under every HUD item")
    }

    /// A streamed run, whose camera follows the character; the cave run's
    /// camera is held at the world's corner around its spawn.
    func testPointerCellRecomputedAsCameraMoves() async throws {
        try await startOnTitle(streamedRun: "gallery:0")
        for line in ["click-tag titleNewRun", "click-tag titleSeedDigit:2", "click-tag titleSeedStart",
                     "until loaded", "wait 1500"] {
            await run(line)
        }
        host.mouseMove(x: viewCentre.x, y: viewCentre.y)
        await host.step(frames: 1)
        let before = try assertBrushPointer(at: viewCentre).sample

        // A held key reaches the simulation only through drawn frames. The
        // camera may still be settling vertically, so wait for it to move
        // sideways, which only the walk does.
        await run("keydown d")
        var after = try assertBrushPointer(at: viewCentre).sample
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while after.viewCenter.x == before.viewCenter.x, Date() < deadline {
            await host.step(frames: 1)
            after = try assertBrushPointer(at: viewCentre).sample
        }
        await run("keyup d")
        XCTAssertNotEqual(after.viewCenter, before.viewCenter, "the camera followed the character")
        XCTAssertNotEqual(after.pointerCell, before.pointerCell)
        XCTAssertEqual(after.canvasX, before.canvasX)
        XCTAssertEqual(after.canvasY, before.canvasY)
    }

    func testPaintHoldFeedsCenter() async throws {
        try await startCaveRun()
        host.mouseDown(x: viewCentre.x, y: viewCentre.y)
        await host.step(frames: 1)
        var pointer = try assertBrushPointer(at: viewCentre)
        XCTAssertTrue(pointer.paintHeld)
        XCTAssertEqual(pointer.paintCell, pointer.sample.pointerCell)

        let dragged = CGPoint(x: viewCentre.x + 29, y: viewCentre.y)
        host.mouseDrag(x: dragged.x, y: dragged.y)
        await host.step(frames: 1)
        pointer = try assertBrushPointer(at: dragged)
        XCTAssertTrue(pointer.paintHeld)
        XCTAssertEqual(pointer.paintCell, host.view.cell(atX: dragged.x, y: dragged.y))

        host.mouseUp(x: dragged.x, y: dragged.y)
        await host.step(frames: 1)
        pointer = try assertBrushPointer(at: dragged)
        XCTAssertFalse(pointer.paintHeld)
        XCTAssertNil(pointer.paintCell)
    }

    func testPauseAndExitHideOutline() async throws {
        try await startCaveRun()
        host.mouseMove(x: viewCentre.x, y: viewCentre.y)
        await host.step(frames: 1)
        XCTAssertTrue(try drawsOutline())

        await run("key escape")
        await host.step(frames: 1)
        XCTAssertTrue(host.model.isPaused)
        XCTAssertNil(try XCTUnwrap(host.model.displayState).brushPointer)
        XCTAssertFalse(try drawsOutline())

        await run("key escape")
        await host.step(frames: 1)
        XCTAssertFalse(host.model.isPaused)
        XCTAssertTrue(try drawsOutline())

        let exit = try XCTUnwrap(NSEvent.enterExitEvent(
            with: .mouseExited, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: host.window.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0,
            userData: nil))
        host.view.mouseExited(with: exit)
        await host.step(frames: 1)
        XCTAssertNil(host.view.pointerLocation)
        XCTAssertNil(try XCTUnwrap(host.model.displayState).brushPointer)
        XCTAssertFalse(try drawsOutline())
    }

    func testLoadingTransitionHidesOutline() async throws {
        try await startCaveRun()
        host.mouseMove(x: viewCentre.x, y: viewCentre.y)
        await host.step(frames: 1)
        XCTAssertNotNil(try XCTUnwrap(host.model.displayState).brushPointer)

        // Read before any await, so no frame can finish the load first.
        host.model.restart()
        XCTAssertNotNil(host.model.loadingProgress)
        XCTAssertEqual(host.model.appScreen, .playing)
        XCTAssertFalse(host.model.isPaused)
        XCTAssertNil(try XCTUnwrap(host.model.displayState).brushPointer)
        XCTAssertFalse(try drawsOutline())

        await run("until loaded")
        await host.step(frames: 2)
        XCTAssertNil(host.model.loadingProgress)
        XCTAssertNotNil(try XCTUnwrap(host.model.displayState).brushPointer)
        XCTAssertTrue(try drawsOutline())
    }

    func testHUDPressStillTracksPointer() async throws {
        let (_, world) = try await openPickerOnARun()
        let swatch = try XCTUnwrap(session.clickableElements().first {
            if case .selectMaterial = $0.tag { return true }
            return false
        }).center
        host.mouseMove(x: world.x, y: world.y)
        await host.step(frames: 1)
        XCTAssertTrue(try drawsOutline())

        host.mouseDown(x: swatch.x, y: swatch.y)
        await host.step(frames: 1)
        let location = try XCTUnwrap(host.view.pointerLocation)
        XCTAssertEqual(location.x, swatch.x, accuracy: 0.001)
        XCTAssertEqual(location.y, swatch.y, accuracy: 0.001)
        XCTAssertFalse(try drawsOutline())

        host.mouseUp(x: swatch.x, y: swatch.y)
        host.mouseMove(x: world.x, y: world.y)
        await host.step(frames: 1)
        XCTAssertTrue(try drawsOutline())
    }
}
#endif
