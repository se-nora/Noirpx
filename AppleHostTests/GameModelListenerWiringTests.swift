import GamePersistence
import SimulationCore
import XCTest
@testable import Noirpx

/// `GameModel.update(at:)` feeds the audio listener through
/// `AudioEngine.updateListener(target:tick:)`, not a hard set.
@MainActor
final class GameModelListenerWiringTests: XCTestCase {

    private static let seed: UInt64 = 2

    override func setUp() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        SaveStore.setSharedForTesting(SaveStore(directory: directory))
    }

    override func tearDown() async throws {
        SaveStore.setSharedForTesting(nil)
    }

    // MARK: - Helpers

    private func makeModel(settings: InMemorySettingsStorage = InMemorySettingsStorage(),
                           audio: InMemoryAudioSettingsStorage = InMemoryAudioSettingsStorage(),
                           startsSimulationThread: Bool = false) -> (model: GameModel, engine: AudioEngine) {
        let engine = AudioEngine(router: AudioRouter(storage: audio), engineStartMode: .skipped)
        let model = GameModel(settingsStorage: settings, audioEngine: engine,
                              startsSimulationThread: startsSimulationThread)
        return (model, engine)
    }

    private func update(_ model: GameModel) {
        model.update(at: ProcessInfo.processInfo.systemUptime)
    }

    // MARK: - Tests

    func testRunFrameSeedsListenerAtBodyCenterAndSmoothsAfterwards() throws {
        let (model, engine) = makeModel()
        model.startTitleRun(seed: Self.seed)
        model.simulationWorker.pump(steps: 0)
        update(model)

        let center = try XCTUnwrap(model.currentBundle?.character.cameraCenter)
        XCTAssertEqual(engine.smoothedListenerPosition, SIMD2<Float>(Float(center.x), Float(center.y)))
        XCTAssertEqual(engine.listenerPosition, center)
        XCTAssertEqual(engine.listenerVelocity, .zero)

        model.simulationWorker.pump(steps: 5)
        update(model)
        let smoothed = try XCTUnwrap(engine.smoothedListenerPosition)
        XCTAssertEqual(engine.listenerPosition,
                       CellPosition(x: Int(smoothed.x.rounded()), y: Int(smoothed.y.rounded())))
    }

    func testRestartReseedsWithoutGlide() throws {
        let (model, engine) = makeModel()
        model.startTitleRun(seed: Self.seed)
        model.simulationWorker.pump(steps: 0)
        update(model)
        model.simulationWorker.pump(steps: 5)
        update(model)
        let generationBefore = try XCTUnwrap(model.currentBundle?.runGeneration)

        model.restart()
        update(model)
        model.simulationWorker.pump(steps: 0)
        update(model)

        let bundle = try XCTUnwrap(model.currentBundle)
        XCTAssertGreaterThan(bundle.runGeneration, generationBefore)
        XCTAssertEqual(engine.listenerPosition, bundle.character.cameraCenter)
        XCTAssertEqual(engine.listenerVelocity, .zero)
    }
}
