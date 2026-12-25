@testable import CaptureComparison
@testable import SandboxScenarios
import GamePresentation
import SimulationCore
import XCTest

/// The `streamed-lit-background` showcase: its two biome backgrounds and the
/// light sweeping over them appear at the measured ticks inside the time box.
final class StreamedLitBackgroundTests: XCTestCase {
    private let scenario = SandboxScenario.streamedLitBackground
    /// The first captured tick at which empty resident cells in the view show
    /// both biome styles, as measured.
    private let bothStylesTick = 28
    /// The first captured tick at which an empty cell in the view turns from
    /// shadowed (light 0) to lit while both styles are shown, as measured.
    private let firstTransitionTick = 28
    /// The last tick at which the character's center moves vertically: it
    /// stands on the hall floor from here on, as measured.
    private let landedTick = 45
    /// The tick of the `move(0)` input that ends the walk.
    private let walkEndTick = 100
    /// The last captured tick at which an empty cell turns from shadowed to
    /// lit, as measured.
    private let lastTransitionTick = 100

    /// What one captured frame of the follow camera shows at the default
    /// video size.
    private struct FrameReading {
        /// Background styles of the empty resident cells in the view.
        var styles: Set<UInt8> = []
        /// Empty cells with light strictly between 0 and 255 next to an
        /// empty cell with light 0.
        var penumbraCells = 0
        /// Empty cells with light 0.
        var shadowed: Set<CellPosition> = []
        /// Empty cells with light above 0.
        var lit: Set<CellPosition> = []
    }

    private func read(_ run: StreamedRun) throws -> (FrameReading, BackgroundBiomeSource) {
        let streamed = try XCTUnwrap(scenario.streamed)
        let viewport = try XCTUnwrap(ScenarioRender.streamedViewport(
            center: run.character.cameraCenter, longEdgeCells: streamed.cameraLongEdgeCells,
            width: ScenarioCommand.defaultWidth, height: ScenarioCommand.defaultHeight))
        let background = BackgroundBiomeSource.streamed(generator: run.world.generator,
                                                       residentChunks: run.residentChunks)
        let light = ScenarioRender.frameLightMap(snapshot: run.snapshot, viewport: viewport,
                                                 character: run.character, witch: nil, creatures: run.creatures,
                                                 residentChunks: run.residentChunks, background: background)
        let columns = viewport.columns
        let rows = viewport.rows
        let originX = viewport.center.x - columns / 2
        let topY = viewport.center.y + rows / 2 - 1
        var reading = FrameReading()
        var values = [Int](repeating: -1, count: columns * rows)
        for row in 0..<rows {
            for column in 0..<columns {
                let cell = CellPosition(x: originX + column, y: topY - row)
                guard run.residentChunks.contains(ChunkPosition(cell: cell)), try run.snapshot.material(at: cell) == .empty else {
                    continue
                }
                if case .columns(let bands) = background {
                    reading.styles.insert(bands.style(atX: cell.x, depth: -1 - cell.y))
                }
                let index = (row * columns + column) * 4
                let value = Int(max(light[index], light[index + 1], light[index + 2]))
                values[row * columns + column] = value
                if value == 0 {
                    reading.shadowed.insert(cell)
                } else {
                    reading.lit.insert(cell)
                }
            }
        }
        for row in 1..<(rows - 1) {
            for column in 1..<(columns - 1) {
                let value = values[row * columns + column]
                guard value > 0, value < 255 else { continue }
                if [-1, 1, -columns, columns].contains(where: { values[row * columns + column + $0] == 0 }) {
                    reading.penumbraCells += 1
                }
            }
        }
        return (reading, background)
    }

    /// The view shows the Flooded Galleries' and the Frozen Vault's styles
    /// together from the measured tick on, through a per-column background;
    /// the standing character's light has penumbra cells at every captured
    /// frame after landing; background cells turn from shadowed to lit first
    /// and last at the measured ticks, none after the walk ends; the time box
    /// ends 30 ticks after the last one, the character alive at full health.
    func testBothBiomeBackgroundsAndTheSweepingLightAppearAtTheMeasuredTicks() throws {
        let streamed = try XCTUnwrap(scenario.streamed)
        XCTAssertEqual(scenario.runKind, .streamed)
        XCTAssertEqual(streamed.start, .corridor(depth: 16_500))
        for tick in [bothStylesTick, landedTick, walkEndTick, lastTransitionTick] {
            XCTAssertTrue(scenario.durationRationale.contains("tick \(tick)"), "tick \(tick)")
        }
        XCTAssertEqual(scenario.durationTicks, lastTransitionTick + 30)
        let upper = try XCTUnwrap(BackgroundPattern.styleIndex(forBiome: "Flooded Galleries"))
        let lower = try XCTUnwrap(BackgroundPattern.styleIndex(forBiome: "Frozen Vault"))

        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        let startX = runner.run.character.cameraCenter.x
        let boundary = runner.run.world.generator.bandBoundaryDepth(4, atX: startX)
        XCTAssertGreaterThan(boundary, 16_500)
        var previousShadowed: Set<CellPosition> = []
        var previousY = runner.run.character.cameraCenter.y
        var lastVerticalMove: Int?
        var bothShown: Int?
        var firstTransition: Int?
        var lastTransition: Int?
        while !runner.isFinished {
            try runner.step()
            let y = runner.run.character.cameraCenter.y
            if y != previousY { lastVerticalMove = runner.tick }
            previousY = y
            guard runner.tick % ScenarioRender.ticksPerFrame == 0 || runner.isFinished else { continue }
            let (reading, background) = try read(runner.run)
            if bothShown == nil, reading.styles == [upper, lower] {
                bothShown = runner.tick
                guard case .columns = background else {
                    return XCTFail("tick \(runner.tick): background \(background) is not per column")
                }
            }
            if runner.tick >= bothStylesTick {
                XCTAssertEqual(reading.styles, [upper, lower], "tick \(runner.tick)")
            }
            if runner.tick > landedTick {
                XCTAssertGreaterThan(reading.penumbraCells, 0, "tick \(runner.tick)")
            }
            if !reading.lit.isDisjoint(with: previousShadowed) {
                if firstTransition == nil, reading.styles.count == 2 { firstTransition = runner.tick }
                lastTransition = runner.tick
            }
            previousShadowed = reading.shadowed
        }
        XCTAssertEqual(bothShown, bothStylesTick)
        XCTAssertEqual(firstTransition, firstTransitionTick)
        XCTAssertEqual(lastTransition, lastTransitionTick)
        XCTAssertEqual(lastVerticalMove, landedTick)
        XCTAssertEqual(runner.run.vitals.outcome, .playing)
        XCTAssertEqual(runner.run.vitals.healthThousandths, PlayerVitals.baseMaxHealth * 1000)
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
