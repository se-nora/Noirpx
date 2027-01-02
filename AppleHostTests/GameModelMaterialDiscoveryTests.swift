import XCTest
import GamePresentation
import GamePersistence
import SimulationCore
@testable import Noirpx

/// `GameModel.update(at:)` discovers the materials of the snapshots the
/// simulation worker publishes.
@MainActor
final class GameModelMaterialDiscoveryTests: XCTestCase {

    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx_gmdiscovery_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        SaveStore.setSharedForTesting(nil)
        try? FileManager.default.removeItem(at: tempDir)
        tempDir = nil
        super.tearDown()
    }

    /// A material the run does not hold yet, painted far from the player, so
    /// only the scan of the published snapshot can discover it.
    func testMaterialAppearingInARunBecomesDiscovered() throws {
        SaveStore.setSharedForTesting(SaveStore(directory: tempDir))
        let model = GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false)
        model.startTitleRun(seed: DailyWorld.seed)
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while model.loadingProgress != nil, Date() < deadline {
            stepFrame(model)
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertNil(model.loadingProgress, "Loading screen never dismissed")
        XCTAssertFalse(model.materialDiscovery.discovered.isEmpty, "the first frame discovers the world's materials")

        let material = try XCTUnwrap([Material.sanctuaryWall, .gold, .magicLiquid, .slime, .gunpowder]
            .first { !model.materialDiscovery.discovered.contains($0) })
        let center = try XCTUnwrap(model.currentBundle).character.cameraCenter
        model.selectedMaterial = material
        model.paint(CellPosition(x: center.x < 512 ? 1000 : 24, y: 256))
        for _ in 0..<10 where !model.materialDiscovery.discovered.contains(material) {
            stepFrame(model)
        }

        XCTAssertTrue(model.materialDiscovery.discovered.contains(material))
    }

    /// One worker tick and the frame that reads it.
    private func stepFrame(_ model: GameModel) {
        model.simulationWorker.pump(steps: 1)
        model.update(at: ProcessInfo.processInfo.systemUptime)
    }
}
