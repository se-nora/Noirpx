import WorldTestSupport
import XCTest
import GamePresentation
@testable import SimulationCore

/// The heaviest dig the store's bound is sized for: one paint in each chunk of
/// a 3-chunk-wide column on every chunk row, top to bottom, with the camera's
/// priority residency. Every written chunk is kept (1,536) without a revert,
/// and a run holding that world saves within the byte bound.
final class StreamedWorldHeavyDigTests: XCTestCase {
    private let seed: UInt64 = DailyWorld.seed

    /// Store plus flagged resident chunks: every written chunk the world keeps.
    private func keptWrittenChunks(_ world: StreamedWorld) -> Int {
        world.store.count + world.residentChunks.filter { world.simulation.isExternallyModified($0) }.count
    }

    /// At the bottom the column's three chunks of every row more than
    /// `priorityKeepGap` rows above the view are stored and the rest are
    /// flagged residents: a chunk is evicted only beyond the keep gap of the
    /// view, the descent leaves each row behind once, and 1,536 stays under
    /// the store's bound, so nothing is reverted.
    func testFullDepthThreeWideDigStaysUnderBound() throws {
        let columnChunkX = 128
        var world = try StreamedWorld(seed: seed)
        var camera = StreamedRunCamera()
        var focus = CellPosition(x: 8_192, y: -40)
        var residency = camera.residency(focus: focus)
        _ = try world.recenter(on: focus, visible: residency.visible, priorities: residency.priorities)
        var painted = 0
        for row in stride(from: StreamedWorld.worldChunks.y.upperBound, through: StreamedWorld.worldChunks.y.lowerBound,
                          by: -1) {
            let rowCenterY = row * 64 + 32
            while focus.y != rowCenterY {
                let step = max(-StreamedWorld.maxFocusStepPerTick,
                               min(StreamedWorld.maxFocusStepPerTick, rowCenterY - focus.y))
                focus = CellPosition(x: focus.x, y: focus.y + step)
                residency = camera.residency(focus: focus)
                _ = try world.stream(focus: focus, visible: residency.visible, priorities: residency.priorities)
                guard keptWrittenChunks(world) == painted else {
                    return XCTFail("row \(row), focus \(focus): kept \(keptWrittenChunks(world)) of \(painted)")
                }
            }
            for chunkX in (columnChunkX - 1)...(columnChunkX + 1) {
                // The column runs through sanctuaries, whose walls take no paint:
                // a floor or ceiling can fill the chunk's whole middle row.
                let candidates = (0..<64).lazy.flatMap { dy in
                    (0..<64).lazy.map { dx in
                        CellPosition(x: chunkX * 64 + (dx + 32) % 64, y: row * 64 + (dy + 32) % 64)
                    }
                }
                let cell = try XCTUnwrap(candidates.first { !world.simulation.material(at: $0).isIndestructible },
                                         "a cell of chunk (\(chunkX), \(row)) that can be painted")
                let material: Material = world.simulation.material(at: cell) == .solid ? .empty : .solid
                try world.enqueue(SimulationCommand(tick: world.currentTick + 1, position: cell, material: material))
            }
            residency = camera.residency(focus: focus)
            _ = try world.advance(focus: focus, visible: residency.visible, priorities: residency.priorities)
            painted += 3
            guard keptWrittenChunks(world) == painted else {
                return XCTFail("row \(row) after the paints: kept \(keptWrittenChunks(world)) of \(painted)")
            }
        }
        let rows = StreamedWorld.worldChunks.y.count
        let keptTopRow = StreamedRunCamera.visibleChunks(focus: focus).y.upperBound + StreamedWorld.priorityKeepGap
        let residentRows = keptTopRow - StreamedWorld.worldChunks.y.lowerBound + 1
        XCTAssertEqual(painted, 3 * rows)
        XCTAssertEqual(painted, 1_536)
        XCTAssertEqual(keptWrittenChunks(world), 1_536)
        XCTAssertEqual(world.store.count, 3 * (rows - residentRows), "every column chunk the view left behind")
        XCTAssertEqual(world.stats.revertedModifiedChunks, 0)
        XCTAssertLessThanOrEqual(world.store.count, ModifiedChunkStore.shippedBound)
        XCTAssertLessThanOrEqual(world.store.storedPayloadBytes, ModifiedChunkStore.maximumPayloadBytes)
        print("STREAMED-HEAVY-DIG stored=\(world.store.count) kept=\(keptWrittenChunks(world)) "
              + "storedPayloadBytes=\(world.store.storedPayloadBytes) reverted=\(world.stats.revertedModifiedChunks)")

        // No character's camera gives a focus this close to the world's
        // floor, so the view first moves up to the lowest focus a run holds.
        let runFocus = StreamedRun.focus(forCameraCenter: focus)
        while focus != runFocus {
            let step = min(StreamedWorld.maxFocusStepPerTick, runFocus.y - focus.y)
            focus = CellPosition(x: focus.x, y: focus.y + step)
            residency = camera.residency(focus: focus)
            _ = try world.stream(focus: focus, visible: residency.visible, priorities: residency.priorities)
        }
        XCTAssertEqual(world.stats.revertedModifiedChunks, 0)
        let character = FixtureCharacter(position: CellPosition(x: focus.x - FixtureCharacter.width / 2,
                                                               y: focus.y - FixtureCharacter.height / 2))
        let run = try StreamedRun(restoring: .spawnPad, world: world, character: character, vitals: PlayerVitals(),
                                  usedSanctuaries: 0, gold: StreamedGold(), killed: [])
        let codec = StreamedRunCodec()
        let bytes = try codec.encode(run, wands: .streamedRunStart(seed: run.seed))
        XCTAssertLessThanOrEqual(bytes.count, StreamedRunCodec.maximumEncodedByteCount)
        XCTAssertEqual(try codec.decode(bytes).run.world.store, world.store)
        print("STREAMED-HEAVY-DIG-SAVE stored=\(world.store.count) encodedBytes=\(bytes.count)")
    }
}
