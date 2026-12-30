import GamePersistence
import SimulationCore
import XCTest
@testable import Noirpx

/// `GameModel.update(at:)` feeds the audio listener through
/// `AudioEngine.updateListener(target:tick:)`, not a hard set.
@MainActor
final class GameModelListenerWiringTests: XCTestCase {

    private static let seed: UInt64 = DailyWorld.seed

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

    /// `.nextLevel` bumps `runGeneration` without a pending run request and
    /// without the tick moving backward, so only the generation check reseeds.
    func testNextLevelGenerationChangeReseedsWithoutGlide() throws {
        let (model, engine) = makeModel()
        model.startTitleRun(seed: DailyWorld.seed)
        model.simulationWorker.pump(steps: 0)
        update(model)

        // Dig a shaft under the character so completion latches mid-fall.
        let start = try XCTUnwrap(model.currentBundle)
        let bounds = try XCTUnwrap(start.worldBounds)
        let bandY = bounds.y.lowerBound + start.worldSize.height / CaveRun.completionBandFraction
        let position = start.character.position
        var cells: [CellPosition] = []
        for y in stride(from: position.y - 1, through: bandY - 4, by: -1) {
            for x in (position.x - 1)...(position.x + FixtureCharacter.width) {
                cells.append(CellPosition(x: x, y: y))
            }
        }
        let perTick = Simulation.maxSpellCommandsPerTick
        for first in stride(from: 0, to: cells.count, by: perTick) {
            for cell in cells[first..<min(first + perTick, cells.count)] {
                model.simulationWorker.enqueueCommand(.paint(at: cell, material: .empty), targetTick: 0)
            }
            model.simulationWorker.pump(steps: 1)
        }
        // No model frame runs while the worker falls, so the listener's last
        // tick stays at the start of level 1 and the level-2 tick (which
        // restarts at 1) is forward of it.
        for _ in 0..<600 {
            if model.currentBundle?.isLevelComplete == true { break }
            model.simulationWorker.pump(steps: 1)
        }
        let latched = try XCTUnwrap(model.currentBundle)
        XCTAssertTrue(latched.isLevelComplete, "the exit band was not reached")
        let oldPosition = try XCTUnwrap(engine.listenerPosition)
        let oldTick = start.tick

        // .nextLevel bumps runGeneration in the worker; no run request is pending.
        model.simulationWorker.enqueueCommand(.nextLevel, targetTick: 0)
        model.simulationWorker.pump(steps: 0)
        update(model)

        let bundle = try XCTUnwrap(model.currentBundle)
        let center = bundle.character.cameraCenter
        XCTAssertGreaterThan(bundle.runGeneration, latched.runGeneration)
        XCTAssertGreaterThanOrEqual(bundle.tick, oldTick,"the tick must not move backward on this path")
        XCTAssertNotEqual(center, oldPosition, "the body center must jump")
        XCTAssertEqual(engine.listenerPosition, center)
        XCTAssertEqual(engine.listenerVelocity, .zero)
        XCTAssertEqual(engine.smoothedListenerPosition, SIMD2<Float>(Float(center.x), Float(center.y)))
    }
}
