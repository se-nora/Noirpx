@testable import CaptureComparison
@testable import SandboxScenarios
import GamePresentation
import SimulationCore
import XCTest

final class StreamedBandBoundaryTests: XCTestCase {
    private let scenario = SandboxScenario.streamedBandBoundary
    /// Band 3's pocket materials (Flooded Galleries).
    private let upperMaterials: Set<Material> = [.water, .slime]
    /// Band 4's pocket materials (Frozen Vault).
    private let lowerMaterials: Set<Material> = [.ice, .gold]
    /// The first completed tick at which the band of the character's center
    /// is 4 instead of 3, as measured.
    private let crossingTick = 143
    /// The first completed tick at which the character has left the sanctuary
    /// through the undercroft floor, as measured.
    private let undercroftExitTick = 270
    /// The first completed tick by which the follow camera, at the default
    /// video size, has shown a band-3 and a band-4 pocket material, as
    /// measured.
    private let bothBiomesShownTick = 271
    /// The first completed tick at which the same camera has shown each pocket
    /// material of the two bands that the scenario shows at all, as measured.
    private let firstShownTicks: [Material: Int] = [.water: 1, .slime: 88, .ice: 271, .gold: 289]

    /// The materials of `targets` that lie in the follow camera's view of
    /// `run` at the scenario's long edge and the default video size.
    private func shown(_ run: StreamedRun, among targets: Set<Material>) throws -> Set<Material> {
        let streamed = try XCTUnwrap(scenario.streamed)
        let viewport = try XCTUnwrap(ScenarioRender.streamedViewport(
            center: run.character.cameraCenter, longEdgeCells: streamed.cameraLongEdgeCells,
            width: ScenarioCommand.defaultWidth, height: ScenarioCommand.defaultHeight))
        let range = viewport.visibleCellRange
        var result: Set<Material> = []
        for chunk in viewport.visibleChunks.positions {
            guard let cells = run.snapshot.chunk(at: chunk)?.cells else { continue }
            let wanted = targets.filter { cells.contains($0) }
            guard !wanted.isEmpty else { continue }
            let chunkX = chunk.x * Simulation.chunkWidth
            let chunkY = chunk.y * Simulation.chunkWidth
            for y in chunkY..<(chunkY + Simulation.chunkWidth) where range.y.contains(y) {
                for x in chunkX..<(chunkX + Simulation.chunkWidth) where range.x.contains(x) {
                    let material = try run.snapshot.material(at: CellPosition(x: x, y: y))
                    if wanted.contains(material) { result.insert(material) }
                }
            }
        }
        return result
    }

    private func band(_ run: StreamedRun) -> Int {
        run.world.generator.band(at: run.character.cameraCenter)
    }

    /// The character's center first crosses from band 3 into band 4 at the
    /// measured tick, inside the sanctuary, stays in band 4 once it has left
    /// through the undercroft floor, and by the other measured tick the camera
    /// has shown a pocket material of each band; each material first shows at
    /// its measured tick, and the time box ends 30 ticks after the later of
    /// the exit and the tick that has shown both bands.
    func testDescentCrossesTheSanctuaryAndShowsBothBiomesAtTheMeasuredTicks() throws {
        let streamed = try XCTUnwrap(scenario.streamed)
        XCTAssertEqual(scenario.runKind, .streamed)
        XCTAssertEqual(streamed.start, .corridor(depth: 16_200))
        XCTAssertEqual(StreamedWorldGenerator.pocketMaterials(band: 3), [.water, .slime])
        XCTAssertEqual(StreamedWorldGenerator.pocketMaterials(band: 4), [.ice, .gold])
        XCTAssertTrue(scenario.durationRationale.contains(String(crossingTick)))
        XCTAssertTrue(scenario.durationRationale.contains(String(undercroftExitTick)))
        XCTAssertTrue(scenario.durationRationale.contains(String(bothBiomesShownTick)))
        XCTAssertEqual(scenario.durationTicks, max(undercroftExitTick, bothBiomesShownTick) + 30)

        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        XCTAssertEqual(band(runner.run), 3)
        XCTAssertEqual(runner.run.biomeName, "Flooded Galleries")
        var crossed: Int?
        var entered = false
        var exited: Int?
        var bothShown: Int?
        var firstShown: [Material: Int] = [:]
        while !runner.isFinished {
            try runner.step()
            let current = band(runner.run)
            if crossed == nil && current == 4 {
                crossed = runner.tick
                XCTAssertNotNil(runner.run.sanctuaryIndex)
            }
            if runner.run.sanctuaryIndex != nil {
                entered = true
            } else if entered && exited == nil {
                exited = runner.tick
            }
            if runner.tick >= undercroftExitTick {
                XCTAssertEqual(current, 4, "tick \(runner.tick)")
            }
            for material in try shown(runner.run, among: upperMaterials.union(lowerMaterials))
            where firstShown[material] == nil {
                firstShown[material] = runner.tick
            }
            let seen = Set(firstShown.keys)
            if bothShown == nil && !seen.isDisjoint(with: upperMaterials) && !seen.isDisjoint(with: lowerMaterials) {
                bothShown = runner.tick
            }
        }
        XCTAssertEqual(crossed, crossingTick)
        XCTAssertEqual(exited, undercroftExitTick)
        XCTAssertEqual(bothShown, bothBiomesShownTick)
        XCTAssertEqual(firstShown, firstShownTicks)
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
