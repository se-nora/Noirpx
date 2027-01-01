import Dispatch
import Foundation
import XCTest
import GamePersistence
import GamePresentation
@testable import SimulationCore

/// What the heaviest dig the store is sized for costs to save and load: the
/// 1,536-chunk world of `StreamedWorldHeavyDigTests`, encoded by the app's own
/// entry point, decoded with the worker count a load uses, and written to and
/// read back from a slot file. The per-step checks of the dig are that test's.
final class StreamedSaveHeavyDigBenchmark: XCTestCase {
    private let seed: UInt64 = 0x5717_EA3D_0000_0021
    private let sampleCount = 3

    private func milliseconds(_ nanoseconds: UInt64) -> Double {
        Double(nanoseconds) / 1_000_000
    }

    private func format(_ samples: [UInt64]) -> String {
        "[" + samples.map { String(format: "%.1f", milliseconds($0)) }.joined(separator: ",") + "]"
    }

    private func median(_ samples: [UInt64]) -> String {
        String(format: "%.1f", milliseconds(samples.sorted()[1]))
    }

    private func timed<T>(_ body: () throws -> T) rethrows -> (value: T, nanoseconds: UInt64) {
        let start = DispatchTime.now().uptimeNanoseconds
        let value = try body()
        return (value, DispatchTime.now().uptimeNanoseconds - start)
    }

    /// Digs one paint into each chunk of a 3-chunk column on every chunk row,
    /// top to bottom, then returns the view to the lowest focus a run holds.
    private func heavyDigRun() throws -> (run: StreamedRun, dugChunks: Int, reverted: Int) {
        let columnChunkX = 128
        var world = try StreamedWorld(seed: seed)
        var camera = StreamedRunCamera()
        var focus = CellPosition(x: 8_192, y: -40)
        var residency = camera.residency(focus: focus)
        _ = try world.recenter(on: focus, visible: residency.visible, priorities: residency.priorities)
        var dug = 0
        for row in stride(from: StreamedWorld.worldChunks.y.upperBound, through: StreamedWorld.worldChunks.y.lowerBound,
                          by: -1) {
            let rowCenterY = row * 64 + 32
            while focus.y != rowCenterY {
                let step = max(-StreamedWorld.maxFocusStepPerTick,
                               min(StreamedWorld.maxFocusStepPerTick, rowCenterY - focus.y))
                focus = CellPosition(x: focus.x, y: focus.y + step)
                residency = camera.residency(focus: focus)
                _ = try world.stream(focus: focus, visible: residency.visible, priorities: residency.priorities)
            }
            for chunkX in (columnChunkX - 1)...(columnChunkX + 1) {
                let cell = CellPosition(x: chunkX * 64 + 32, y: rowCenterY)
                let material: Material = world.simulation.material(at: cell) == .solid ? .empty : .solid
                try world.enqueue(SimulationCommand(tick: world.currentTick + 1, position: cell, material: material))
            }
            residency = camera.residency(focus: focus)
            _ = try world.advance(focus: focus, visible: residency.visible, priorities: residency.priorities)
            dug += 3
        }
        let runFocus = StreamedRun.focus(forCameraCenter: focus)
        while focus != runFocus {
            let step = min(StreamedWorld.maxFocusStepPerTick, runFocus.y - focus.y)
            focus = CellPosition(x: focus.x, y: focus.y + step)
            residency = camera.residency(focus: focus)
            _ = try world.stream(focus: focus, visible: residency.visible, priorities: residency.priorities)
        }
        let character = FixtureCharacter(position: CellPosition(x: focus.x - FixtureCharacter.width / 2,
                                                               y: focus.y - FixtureCharacter.height / 2))
        let run = try StreamedRun(restoring: .spawnPad, world: world, character: character, vitals: PlayerVitals(),
                                  usedSanctuaries: 0, gold: StreamedGold(), killed: [])
        return (run, dug, world.stats.revertedModifiedChunks)
    }

    func testHeavyDigSaveCost() throws {
        guard ProcessInfo.processInfo.environment["NOIRPX_BENCHMARK"] == "1" else {
            throw XCTSkip("Set NOIRPX_BENCHMARK=1 to run the heavy-dig save cost benchmark.")
        }
        let dug = try heavyDigRun()
        let run = dug.run
        XCTAssertEqual(dug.dugChunks, 1_536)
        XCTAssertEqual(dug.reverted, 0)

        // The app's save path encodes through RunSavePreparation.streamedSaveBytes.
        var encodeNanoseconds: [UInt64] = []
        var encodings: [[UInt8]] = []
        for _ in 0..<sampleCount {
            let sample = try timed {
                try RunSavePreparation.streamedSaveBytes(run: run, wands: .streamedRunStart(seed: run.seed))
            }
            encodeNanoseconds.append(sample.nanoseconds)
            encodings.append(sample.value)
        }
        let bytes = encodings[0]
        XCTAssertLessThanOrEqual(bytes.count, StreamedRunCodec.maximumEncodedByteCount)
        XCTAssertTrue(encodings.allSatisfy { $0 == bytes }, "encoding the same run is byte-identical")

        let codec = StreamedRunCodec()
        var decodeNanoseconds: [UInt64] = []
        for _ in 0..<sampleCount {
            let sample = try timed { try codec.decode(bytes, workers: 2) }
            decodeNanoseconds.append(sample.nanoseconds)
        }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx-heavy-dig-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SaveStore(directory: directory)
        let metadata = SaveSlotMetadataExtraction().metadata(from: run, slot: 1, date: Date(), fileSize: bytes.count)
        try store.save(slot: 1, runBytes: bytes, metadata: metadata)
        var readNanoseconds: [UInt64] = []
        for _ in 0..<sampleCount {
            let sample = try timed { () throws -> [UInt8] in
                guard case .opened(let payload) = try store.openPayload(slot: 1) else {
                    XCTFail("the saved slot did not open")
                    return []
                }
                return try payload.readBytes()
            }
            readNanoseconds.append(sample.nanoseconds)
            XCTAssertEqual(sample.value, bytes, "the slot returns the encoded bytes")
        }

        #if DEBUG
        let build = "debug"
        #else
        let build = "release"
        #endif
        let bytesPerDugChunk = String(format: "%.1f", Double(bytes.count) / Double(dug.dugChunks))
        print("STREAMED-SAVE-HEAVY-DIG dugChunks=\(dug.dugChunks) encodedBytes=\(bytes.count) "
              + "bytesPerDugChunk=\(bytesPerDugChunk) encodeMs=\(format(encodeNanoseconds)) "
              + "encodeMedianMs=\(median(encodeNanoseconds)) decodeMs=\(format(decodeNanoseconds)) "
              + "decodeMedianMs=\(median(decodeNanoseconds)) readMs=\(format(readNanoseconds)) "
              + "readMedianMs=\(median(readNanoseconds)) decodeWorkers=2 cache=warm build=\(build) "
              + "(not iPhone evidence)")
    }
}
