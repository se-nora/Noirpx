@testable import CaptureComparison
@testable import SandboxScenarios
import GamePresentation
import SimulationCore
import XCTest

final class StreamedBiomeTransitionTests: XCTestCase {
    private let scenario = SandboxScenario.streamedBiomeTransition
    /// Band 3's pocket materials (Flooded Galleries).
    private let upperMaterials: Set<Material> = [.water, .slime]
    /// Band 4's pocket materials (Frozen Vault).
    private let lowerMaterials: Set<Material> = [.ice, .gold]
    /// Rows from the boundary at a column that its blend zone spans: 64 above
    /// it to 63 below it, exclusive of the last (`blendWidth` = 128 rows).
    private let zoneOffsets = -64..<63
    /// The first completed tick at which the character's center lies inside
    /// the blend zone of boundary 4 at its column, as measured.
    private let zoneEntryTick = 22
    /// The first completed tick at which the character's center lies below
    /// the zone again, as measured.
    private let zoneExitTick = 170
    /// The first completed tick at which the follow camera, at the default
    /// video size, holds a band-3 and a band-4 pocket material in the zone's
    /// rows, as measured.
    private let bothBiomesShownTick = 22

    /// The offset in rows of `cell` from boundary 4 at its column.
    private func offset(of cell: CellPosition, in run: StreamedRun) -> Int {
        -1 - cell.y - run.world.generator.bandBoundaryDepth(4, atX: cell.x)
    }

    /// The pocket materials of bands 3 and 4 that lie in the follow camera's
    /// view of `run` at the scenario's long edge and the default video size,
    /// in cells inside the blend zone of boundary 4 at their column.
    private func shownInZone(_ run: StreamedRun) throws -> Set<Material> {
        let streamed = try XCTUnwrap(scenario.streamed)
        let viewport = try XCTUnwrap(ScenarioRender.streamedViewport(
            center: run.character.cameraCenter, longEdgeCells: streamed.cameraLongEdgeCells,
            width: ScenarioCommand.defaultWidth, height: ScenarioCommand.defaultHeight))
        let range = viewport.visibleCellRange
        let targets = upperMaterials.union(lowerMaterials)
        var result: Set<Material> = []
        for chunk in viewport.visibleChunks.positions {
            guard let cells = run.snapshot.chunk(at: chunk)?.cells, targets.contains(where: { cells.contains($0) })
            else { continue }
            let chunkX = chunk.x * Simulation.chunkWidth
            let chunkY = chunk.y * Simulation.chunkWidth
            for y in chunkY..<(chunkY + Simulation.chunkWidth) where range.y.contains(y) {
                for x in chunkX..<(chunkX + Simulation.chunkWidth) where range.x.contains(x) {
                    let position = CellPosition(x: x, y: y)
                    guard zoneOffsets.contains(offset(of: position, in: run)) else { continue }
                    let material = try run.snapshot.material(at: position)
                    if targets.contains(material) { result.insert(material) }
                }
            }
        }
        return result
    }

    /// The character enters the zone at the measured tick, the view holds a
    /// pocket material of each band in the zone's rows at every tick it is
    /// inside from the measured first one, it leaves at the measured tick, and
    /// the time box ends 8 ticks later.
    func testCharacterCrossesTheZoneWithBothBiomesInViewAtTheMeasuredTicks() throws {
        let streamed = try XCTUnwrap(scenario.streamed)
        XCTAssertEqual(scenario.runKind, .streamed)
        XCTAssertEqual(streamed.start, .corridor(depth: 16_700))
        XCTAssertEqual(streamed.cameraLongEdgeCells, 509)
        XCTAssertEqual(StreamedWorldGenerator.pocketMaterials(band: 3), [.water, .slime])
        XCTAssertEqual(StreamedWorldGenerator.pocketMaterials(band: 4), [.ice, .gold])
        XCTAssertTrue(scenario.durationRationale.contains(String(zoneEntryTick)))
        XCTAssertTrue(scenario.durationRationale.contains(String(zoneExitTick)))
        XCTAssertEqual(scenario.durationTicks, zoneExitTick + 8)

        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        XCTAssertEqual(runner.run.biomeName, "Flooded Galleries")
        var entered: Int?
        var exited: Int?
        var bothShown: Int?
        while !runner.isFinished {
            try runner.step()
            let center = runner.run.character.cameraCenter
            let inside = zoneOffsets.contains(offset(of: center, in: runner.run))
            if entered == nil && inside { entered = runner.tick }
            if entered != nil && exited == nil && !inside { exited = runner.tick }
            if exited != nil {
                XCTAssertFalse(inside, "tick \(runner.tick)")
            }
            if inside {
                let shown = try shownInZone(runner.run)
                if bothShown == nil && !shown.isDisjoint(with: upperMaterials) && !shown.isDisjoint(with: lowerMaterials) {
                    bothShown = runner.tick
                }
                if bothShown != nil {
                    XCTAssertFalse(shown.isDisjoint(with: upperMaterials), "tick \(runner.tick)")
                    XCTAssertFalse(shown.isDisjoint(with: lowerMaterials), "tick \(runner.tick)")
                }
            }
        }
        XCTAssertEqual(entered, zoneEntryTick)
        XCTAssertEqual(bothShown, bothBiomesShownTick)
        XCTAssertEqual(exited, zoneExitTick)
        XCTAssertEqual(runner.run.biomeName, "Frozen Vault")
    }

    /// At every captured frame each chunk the follow camera shows is resident,
    /// at the default video size and two smaller ones.
    func testEveryCapturedFollowViewIsResident() throws {
        let streamed = try XCTUnwrap(scenario.streamed)
        let sizes = [(ScenarioCommand.defaultWidth, ScenarioCommand.defaultHeight), (160, 90), (320, 180)]
        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        var frames = 0
        while !runner.isFinished {
            try runner.step()
            guard runner.tick % ScenarioRender.ticksPerFrame == 0 || runner.isFinished else { continue }
            frames += 1
            let resident = runner.run.residentChunks
            for (width, height) in sizes {
                let viewport = try XCTUnwrap(ScenarioRender.streamedViewport(
                    center: runner.run.character.cameraCenter, longEdgeCells: streamed.cameraLongEdgeCells,
                    width: width, height: height))
                let missing = viewport.visibleChunks.positions.filter { !resident.contains($0) }
                XCTAssertEqual(missing, [], "tick \(runner.tick), \(width)x\(height)")
            }
        }
        XCTAssertEqual(frames, (scenario.durationTicks + 1) / 2)
    }

    func testTwoFreshRunnersEndEqual() throws {
        var first = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        var second = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        while !first.isFinished {
            try first.step()
            try second.step()
            XCTAssertEqual(first.run.snapshot.digest, second.run.snapshot.digest, "tick \(first.tick)")
        }
        XCTAssertTrue(second.isFinished)
        XCTAssertEqual(first.run.character, second.run.character)
        XCTAssertEqual(first.fingerprint, second.fingerprint)
    }
}
