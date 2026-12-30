import XCTest
import MetalKit
import GamePresentation
import SimulationCore
@testable import Noirpx

/// The lit path reuses its textures and buffers from `LightingFrameRing`, and
/// `FrameInFlightGate` bounds the frames the GPU has not finished across the
/// lit, HUD-only and loading-screen paths. Frames draw into an offscreen
/// texture; a held frame waits on a shared event so the GPU cannot finish it.
@MainActor
final class LightingFrameRingTests: XCTestCase {
    /// What one renderer reported. Kept apart from the renderer so its
    /// callbacks never retain it.
    private final class Recorder {
        var errors: [String] = []
        var litFrames = 0
        var finishCount = 0
        /// Runs on every frame's command buffer before it commits.
        var finish: (MTLCommandBuffer) -> Void = { _ in }
        var targets: [SIMD2<Int>: MTLTexture] = [:]
    }

    private static let litMessage = "CPU lighting fallback"
    private static let resourcesMessage = "Could not create Metal frame resources."
    private static let encoderMessage = "Could not create render encoder."

    private var device: MTLDevice!

    override func setUp() async throws {
        device = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "No Metal device")
    }

    private func makeModel() -> GameModel {
        GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false)
    }

    private func makeView() -> MTKView {
        let view = MTKView(frame: CGRect(x: 0, y: 0, width: 640, height: 400), device: device)
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        view.autoResizeDrawable = false
        view.drawableSize = CGSize(width: 640, height: 400)
        return view
    }

    /// A renderer for `model` whose frames go to offscreen `.bgra8Unorm`
    /// textures sized from the view and end in `recorder.finish`.
    private func makeRenderer(_ model: GameModel, _ recorder: Recorder,
                              updatesModel: Bool = true) -> MetalRenderer {
        let renderer = MetalRenderer(
            device: device,
            onError: { recorder.errors.append($0) },
            onViewport: { _ in },
            onRasterizeTime: { _ in },
            onLightMapTime: { _ in recorder.litFrames += 1 },
            onFrameTime: { _ in },
            onUpdate: { [weak model] time in if updatesModel { model?.update(at: time) } }
        )
        renderer.setGameModel(model, seed: 1)
        let targetDevice: MTLDevice = device
        renderer.frameTargetProvider = { view in
            let size = SIMD2(Int(view.drawableSize.width), Int(view.drawableSize.height))
            let texture: MTLTexture
            if let cached = recorder.targets[size] {
                texture = cached
            } else {
                let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                    pixelFormat: .bgra8Unorm, width: size.x, height: size.y, mipmapped: false
                )
                descriptor.usage = [.renderTarget]
                guard let created = targetDevice.makeTexture(descriptor: descriptor) else { return nil }
                recorder.targets[size] = created
                texture = created
            }
            return FrameTarget(texture: texture, finish: { commandBuffer in
                recorder.finishCount += 1
                recorder.finish(commandBuffer)
            })
        }
        return renderer
    }

    /// Every frame committed from now on waits for `event` to reach 1.
    private func hold(_ recorder: Recorder, on event: MTLSharedEvent) throws {
        let scratch = try XCTUnwrap(device.makeBuffer(length: 4, options: .storageModeShared))
        recorder.finish = { commandBuffer in
            commandBuffer.encodeWaitForEvent(event, value: 1)
            guard let blit = commandBuffer.makeBlitCommandEncoder() else {
                XCTFail("No blit encoder for the held frame")
                return
            }
            blit.fill(buffer: scratch, range: 0..<4, value: 0)
            blit.endEncoding()
        }
    }

    /// Waits until no frame of `gate` is in flight.
    private func idle(_ gate: FrameInFlightGate, file: StaticString = #filePath, line: UInt = #line) async throws {
        let deadline = Date(timeIntervalSinceNow: hostTestHangLimit)
        while gate.inFlightCount > 0 {
            guard Date() < deadline else {
                XCTFail("\(gate.inFlightCount) frames still in flight after \(Int(hostTestHangLimit)) s", file: file, line: line)
                return
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    /// Waits until `recorder` holds `count` errors; they arrive
    /// through the main queue.
    private func awaitErrors(_ recorder: Recorder, count: Int) async throws {
        let deadline = Date(timeIntervalSinceNow: hostTestHangLimit)
        while recorder.errors.count < count, Date() < deadline {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    // MARK: - Screens

    /// Enters the first catalog scenario whose first frame has a non-ambient
    /// light and returns its index.
    private func enterLitScenario(_ model: GameModel) throws -> Int {
        var litIndex: Int?
        for index in model.sandboxCatalog.indices {
            showScenario(model, index: index)
            let lights = model.currentBundle?.renderFrame?.lightSources ?? []
            if lights.contains(where: { !$0.type.isAmbient }) {
                litIndex = index
                break
            }
            showTitle(model)
        }
        return try XCTUnwrap(litIndex, "No catalog scenario starts with a non-ambient light")
    }

    private func showScenario(_ model: GameModel, index: Int) {
        model.handleActionTag(.titleSandbox)
        model.handleActionTag(.sandboxScenario(index))
        model.simulationWorker.pump(steps: 0)
    }

    private func showTitle(_ model: GameModel) {
        model.handleActionTag(.sandboxToTitle)
        model.simulationWorker.pump(steps: 0)
    }

    // MARK: - Ring

    func testBufferGrowsAndNeverShrinks() throws {
        let ring = LightingFrameRing(device: device, slotCount: 3)
        let small = try XCTUnwrap(ring.buffer(.lightBuffer, holding: (0..<10).map { UInt32($0) }))
        XCTAssertEqual(small.length, 256)
        XCTAssertEqual(ring.resourceCreationCount, 1)

        let large = try XCTUnwrap(ring.buffer(.lightBuffer, holding: (0..<1000).map { UInt32($0) }))
        XCTAssertFalse(large === small, "A larger upload kept the small buffer")
        XCTAssertGreaterThanOrEqual(large.length, 4000)
        XCTAssertEqual(ring.resourceCreationCount, 2)

        let values: [UInt32] = [7, 6, 5, 4, 3]
        let reused = try XCTUnwrap(ring.buffer(.lightBuffer, holding: values))
        XCTAssertTrue(reused === large, "A smaller upload replaced the buffer")
        XCTAssertEqual(ring.resourceCreationCount, 2)
        let stored = Array(UnsafeBufferPointer(start: reused.contents().assumingMemoryBound(to: UInt32.self),
                                               count: values.count))
        XCTAssertEqual(stored, values)

        XCTAssertNil(ring.buffer(.lightBuffer, holding: [UInt32]()), "An empty upload has no buffer")
    }

    func testTextureMatchesSizeExactly() throws {
        let ring = LightingFrameRing(device: device, slotCount: 3)
        var previous: MTLTexture?
        for (index, size) in [(100, 50), (120, 60), (80, 40)].enumerated() {
            let texture = try XCTUnwrap(ring.texture(.materialTexture, width: size.0, height: size.1,
                                                     pixelFormat: .rgba8Unorm, usage: [.shaderRead, .shaderWrite]))
            XCTAssertEqual(texture.width, size.0)
            XCTAssertEqual(texture.height, size.1)
            XCTAssertFalse(texture === previous, "\(size) reused a texture of another size")
            XCTAssertEqual(ring.resourceCreationCount, index + 1)
            previous = texture
        }
        let repeated = ring.texture(.materialTexture, width: 80, height: 40,
                                    pixelFormat: .rgba8Unorm, usage: [.shaderRead, .shaderWrite])
        XCTAssertTrue(repeated === previous, "The same size did not reuse the texture")
        XCTAssertEqual(ring.resourceCreationCount, 3)

        let otherFormat = ring.texture(.materialTexture, width: 80, height: 40,
                                       pixelFormat: .bgra8Unorm, usage: [.shaderRead, .shaderWrite])
        XCTAssertFalse(otherFormat === previous, "Another pixel format reused the texture")
        XCTAssertEqual(otherFormat?.pixelFormat, .bgra8Unorm)
        XCTAssertEqual(ring.resourceCreationCount, 4)

        let otherUsage = ring.texture(.materialTexture, width: 80, height: 40,
                                      pixelFormat: .bgra8Unorm, usage: [.shaderRead])
        XCTAssertFalse(otherUsage === otherFormat, "Another usage reused the texture")
        XCTAssertEqual(otherUsage?.usage, [.shaderRead])
        XCTAssertEqual(ring.resourceCreationCount, 5)
    }

    // MARK: - Lit frames

    func testSteadyStateLitFramesAllocateNothing() async throws {
        let model = makeModel()
        _ = try enterLitScenario(model)
        let recorder = Recorder()
        let renderer = makeRenderer(model, recorder)
        let view = makeView()

        for _ in 0..<3 { renderer.draw(in: view) }
        let created = renderer.lightingRing.resourceCreationCount
        XCTAssertEqual(created, 3 * LightingFrameResource.allCases.count, "Warm-up filled every slot")
        for _ in 0..<120 { renderer.draw(in: view) }

        XCTAssertEqual(renderer.lightingRing.resourceCreationCount, created, "A steady frame created a resource")
        XCTAssertEqual(recorder.litFrames, 123)
        try await idle(renderer.frameGate)
        // Timing assertion: no GPU error within 1 s after the ring is idle.
        try await Task.sleep(nanoseconds: 1_000_000_000)
        XCTAssertEqual(recorder.errors, [])
        XCTAssertEqual(renderer.lightingRing.slotReusedWhileBusyCount, 0)
    }

    func testDrawableSizeChangeRecreatesEverySlotsTextures() async throws {
        let model = makeModel()
        _ = try enterLitScenario(model)
        let recorder = Recorder()
        let renderer = makeRenderer(model, recorder)
        let view = makeView()
        let ring = renderer.lightingRing
        for _ in 0..<3 { renderer.draw(in: view) }

        // Fewer rows than before, so no buffer has to grow.
        let size = CGSize(width: 640, height: 320)
        view.drawableSize = size
        // The witch's picture and her hat's have one size, whatever the drawable's;
        // that of the figure atlas follows the creatures in view.
        let textureCount = LightingFrameResource.allCases.filter {
            $0.isTexture && $0 != .witchTexture && $0 != .hatTexture && $0 != .figureAtlasTexture
        }.count
        for slot in 0..<3 {
            let before = ring.resourceCreationCount
            renderer.draw(in: view)
            XCTAssertEqual(ring.resourceCreationCount, before + textureCount, "Slot \(slot) at the new size")
        }

        let viewport = try XCTUnwrap(MetalRenderer.worldViewport(
            drawableSize: size, followCenter: CellPosition(x: 0, y: 0),
            sandbox: model.currentBundle?.sandbox, worldBounds: nil
        ))
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: Int(viewport.width),
                                             destinationHeight: Int(viewport.height)))
        let cells = (width: viewport.columns, height: viewport.rows)
        let expected: [(LightingFrameResource, (width: Int, height: Int), MTLPixelFormat, MTLTextureUsage)] = [
            (.materialTexture, cells, .rgba8Unorm, [.shaderRead, .shaderWrite]),
            (.witchTexture, (WitchRasterizer.width, WitchRasterizer.height), .rgba8Unorm, [.shaderRead]),
            (.hatTexture, (WitchRasterizer.width, WitchRasterizer.height), .rgba8Unorm, [.shaderRead]),
            (.figureAtlasTexture, (1024, 1024), .rgba8Unorm, [.shaderRead]),
            (.lightTexture, cells, .rgba8Unorm, [.shaderRead, .shaderWrite]),
            (.hudTexture, (canvas.width, canvas.height), .rgba8Unorm, [.shaderRead]),
            (.attenuationTexture, cells, LightAttenuationMask.pixelFormat, [.shaderRead]),
            (.glintTexture, cells, LightAttenuationMask.pixelFormat, [.shaderRead])
        ]
        let created = ring.resourceCreationCount
        // Each frame moves to the next slot: all three already hold the new size.
        for slot in 0..<3 {
            for (resource, size, pixelFormat, usage) in expected {
                XCTAssertNotNil(ring.texture(resource, width: size.width, height: size.height,
                                             pixelFormat: pixelFormat, usage: usage))
                XCTAssertEqual(ring.resourceCreationCount, created, "Slot \(slot) \(resource)")
            }
            renderer.draw(in: view)
        }
        for _ in 0..<30 { renderer.draw(in: view) }

        XCTAssertEqual(ring.resourceCreationCount, created, "A steady frame created a resource")
        XCTAssertEqual(recorder.litFrames, 39)
        try await idle(renderer.frameGate)
        // Timing assertion: no GPU error within 1 s after the ring is idle.
        try await Task.sleep(nanoseconds: 1_000_000_000)
        XCTAssertEqual(recorder.errors, [])
        XCTAssertEqual(ring.slotReusedWhileBusyCount, 0)
    }

    func testInFlightBlocksFourthFrame() async throws {
        let model = makeModel()
        let index = try enterLitScenario(model)
        try await assertFourthFrameBlocks(model, scenario: index, hudOnly: false)
        try await assertFourthFrameBlocks(model, scenario: index, hudOnly: true)
    }

    func testGpuCompletionBeforeSnapshotRecycle() async throws {
        let model = makeModel()
        let _ = try enterLitScenario(model)
        let recorder = Recorder()
        let renderer = makeRenderer(model, recorder)
        let view = makeView()
        let event = try XCTUnwrap(device.makeSharedEvent())
        defer { event.signaledValue = 1 }
        try hold(recorder, on: event)

        // Three draws fill slots 0, 1, 2; the ring wraps back to slot 0.
        for _ in 0..<3 { renderer.draw(in: view) }
        XCTAssertEqual(renderer.frameGate.inFlightCount, 3, "Three held frames are in flight")
        XCTAssertEqual(renderer.lightingRing.slotIndex, 0,
                       "After 3 draws with 3 slots the ring wraps to slot 0 before the 4th draw")

        // The 4th draw reuses slot 0, so it blocks until frame 1 (slot 0's
        // owner) completes and the gate returns its permit.
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { event.signaledValue = 1 }
        let start = ProcessInfo.processInfo.systemUptime
        renderer.draw(in: view)
        let elapsed = ProcessInfo.processInfo.systemUptime - start

        XCTAssertGreaterThanOrEqual(elapsed, 0.25, "The 4th draw blocked for a GPU completion")
        XCTAssertEqual(renderer.lightingRing.slotReusedWhileBusyCount, 0,
                       "Slot 0 was reused only after frame 1's GPU completion")
        XCTAssertEqual(recorder.errors, [], "No GPU error while recycling slot 0")

        try await idle(renderer.frameGate)
    }

    /// Three held lit frames fill the gate; the fourth (lit or HUD-only) frame
    /// returns only after the event releases the first.
    private func assertFourthFrameBlocks(_ model: GameModel, scenario index: Int, hudOnly: Bool) async throws {
        let label = hudOnly ? "HUD-only" : "lit"
        if model.appScreen != .sandbox { showScenario(model, index: index) }
        let recorder = Recorder()
        let renderer = makeRenderer(model, recorder)
        let view = makeView()
        let event = try XCTUnwrap(device.makeSharedEvent())
        defer { event.signaledValue = 1 }
        try hold(recorder, on: event)

        for _ in 0..<3 { renderer.draw(in: view) }
        XCTAssertEqual(renderer.frameGate.inFlightCount, 3, label)
        if hudOnly { showTitle(model) }

        // Timing assertion: the event signals after 0.3 s, so the fourth frame must
        // block at least 0.25 s; load only lengthens the block.
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { event.signaledValue = 1 }
        let start = ProcessInfo.processInfo.systemUptime
        renderer.draw(in: view)
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        XCTAssertEqual(event.signaledValue, 1, "\(label): the fourth frame did not wait for the first")
        XCTAssertGreaterThanOrEqual(elapsed, 0.25, label)
        XCTAssertEqual(recorder.finishCount, 4, "\(label): the fourth frame was not drawn")
        XCTAssertEqual(recorder.litFrames, hudOnly ? 3 : 4, label)

        try await idle(renderer.frameGate)
        XCTAssertEqual(renderer.frameGate.peakInFlightCount, 3, label)
        XCTAssertEqual(renderer.frameGate.acquiredCount, 4, label)
        XCTAssertEqual(renderer.frameGate.releasedCount, 4, label)
        XCTAssertEqual(renderer.lightingRing.slotReusedWhileBusyCount, 0, label)
        XCTAssertEqual(recorder.errors, [], label)
    }

    func testLitAndCanvasFramesReturnEveryPermit() async throws {
        let model = makeModel()
        let index = try enterLitScenario(model)
        let recorder = Recorder()
        let renderer = makeRenderer(model, recorder)
        let view = makeView()

        for _ in 0..<10 { renderer.draw(in: view) }
        showTitle(model)
        for frame in 0..<10 {
            view.drawableSize = CGSize(width: frame.isMultiple(of: 2) ? 640 : 660, height: 400)
            renderer.draw(in: view)
        }
        view.drawableSize = CGSize(width: 640, height: 400)
        showScenario(model, index: index)
        for _ in 0..<10 { renderer.draw(in: view) }

        try await idle(renderer.frameGate)
        let gate = renderer.frameGate
        XCTAssertLessThanOrEqual(gate.peakInFlightCount, 3)
        XCTAssertGreaterThanOrEqual(gate.acquiredCount, 30)
        XCTAssertEqual(gate.acquiredCount, gate.releasedCount)
        XCTAssertEqual(recorder.finishCount, 30)
        XCTAssertEqual(renderer.lightingRing.slotReusedWhileBusyCount, 0)
        XCTAssertEqual(recorder.errors, [])
    }

    // MARK: - Failures

    private enum ForcedFailure {
        case step(MetalRenderer.FrameStep)
        case resource(LightingFrameResource)
    }

    func testForcedFailuresKeepPermitsBalanced() async throws {
        let model = makeModel()
        let index = try enterLitScenario(model)
        var cases: [(failure: ForcedFailure, hudOnly: Bool)] = []
        for step in MetalRenderer.FrameStep.allCases {
            cases.append((.step(step), false))
            // A canvas frame has no compute encoder.
            if step != .computeEncoder { cases.append((.step(step), true)) }
        }
        for resource in LightingFrameResource.allCases {
            cases.append((.resource(resource), false))
        }

        for (failure, hudOnly) in cases {
            if hudOnly {
                if model.appScreen == .sandbox { showTitle(model) }
            } else if model.appScreen != .sandbox {
                showScenario(model, index: index)
            }
            try await assertForcedFailure(failure, hudOnly: hudOnly, model: model)
        }
    }

    private func assertForcedFailure(_ failure: ForcedFailure, hudOnly: Bool, model: GameModel) async throws {
        let label = "\(failure) \(hudOnly ? "HUD-only" : "lit")"
        let recorder = Recorder()
        let renderer = makeRenderer(model, recorder)
        let view = makeView()
        let expectedMessage: String?
        switch failure {
        case .step(let step):
            renderer.failingStepForTesting = step
            switch step {
            case .commandBuffer: expectedMessage = Self.resourcesMessage
            case .renderEncoder: expectedMessage = Self.encoderMessage
            case .computeEncoder: expectedMessage = nil
            }
        case .resource(let resource):
            renderer.lightingRing.failingResourceForTesting = resource
            switch resource {
            case .materialTexture, .witchTexture, .hatTexture, .lightTexture, .hudTexture, .figureAtlasTexture,
                 .figureInstanceBuffer:
                expectedMessage = Self.resourcesMessage
            case .attenuationTexture, .glintTexture, .lightBuffer, .tileOffsetsBuffer, .tileIndicesBuffer:
                expectedMessage = nil
            }
        }

        let gate = renderer.frameGate
        if let expectedMessage {
            // The frame stops before commit: its permit returns on exit.
            for frame in 0..<5 {
                renderer.draw(in: view)
                guard gate.inFlightCount == 0 else {
                    XCTFail("\(label): frame \(frame) kept its permit")
                    return
                }
            }
            XCTAssertEqual(recorder.finishCount, 0, label)
            try await awaitErrors(recorder, count: 5)
            XCTAssertEqual(recorder.errors, Array(repeating: expectedMessage, count: 5), label)
        } else {
            // The CPU lighting fallback draws every frame and reports once.
            for _ in 0..<5 {
                renderer.draw(in: view)
                try await idle(gate)
            }
            XCTAssertEqual(recorder.finishCount, 5, label)
            try await awaitErrors(recorder, count: 1)
            XCTAssertEqual(recorder.errors.count, 1, "\(label): \(recorder.errors)")
            XCTAssertTrue(recorder.errors.first?.contains(Self.litMessage) == true, "\(label): \(recorder.errors)")
        }
        try await idle(gate)
        XCTAssertEqual(gate.acquiredCount, 5, label)
        XCTAssertEqual(gate.releasedCount, 5, label)
        XCTAssertEqual(gate.inFlightCount, 0, label)
    }

    func testLoadingScreenFramesBalancePermits() async throws {
        let model = makeModel()
        model.newRun(seed: DailyWorld.seed)
        XCTAssertNotNil(model.loadingProgress, "The run started without a loading screen")
        let recorder = Recorder()
        let renderer = makeRenderer(model, recorder, updatesModel: false)
        let view = makeView()
        let gate = renderer.frameGate

        let forced: [Int: MetalRenderer.FrameStep] = [2: .commandBuffer, 3: .renderEncoder]
        for frame in 0..<6 {
            renderer.failingStepForTesting = forced[frame]
            renderer.draw(in: view)
            if forced[frame] != nil {
                XCTAssertEqual(gate.inFlightCount, 0, "Forced frame \(frame) kept its permit")
            } else {
                try await idle(gate)
            }
        }

        XCTAssertNotNil(model.loadingProgress, "The loading screen ended")
        XCTAssertEqual(recorder.finishCount, 4)
        XCTAssertEqual(recorder.litFrames, 0)
        try await awaitErrors(recorder, count: 2)
        XCTAssertEqual(recorder.errors, [Self.resourcesMessage, Self.encoderMessage])
        XCTAssertEqual(gate.acquiredCount, 6)
        XCTAssertEqual(gate.releasedCount, 6)
    }

    // MARK: - Teardown

    func testReleasingRendererWithFramesInFlight() async throws {
        let model = makeModel()
        _ = try enterLitScenario(model)
        let recorder = Recorder()
        var renderer: MetalRenderer? = makeRenderer(model, recorder)
        let view = makeView()
        let event = try XCTUnwrap(device.makeSharedEvent())
        defer { event.signaledValue = 1 }
        try hold(recorder, on: event)

        for _ in 0..<3 { renderer?.draw(in: view) }
        weak let gate = renderer?.frameGate
        weak let released = renderer
        XCTAssertEqual(gate?.inFlightCount, 3)
        renderer = nil
        XCTAssertNil(released, "The renderer outlived its last reference")
        XCTAssertNotNil(gate, "The gate went away with frames in flight")

        event.signaledValue = 1
        let deadline = Date(timeIntervalSinceNow: hostTestHangLimit)
        while gate != nil, Date() < deadline {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertNil(gate, "The gate outlived its last frame")
    }
}
