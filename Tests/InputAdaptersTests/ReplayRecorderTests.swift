import Foundation
import InputAdapters
import SimulationCore
import WorldTestSupport
import XCTest

final class ReplayRecorderTests: XCTestCase {
    private static let clock = Date(timeIntervalSince1970: 1_800_000_000.75)
    private static let clockText = "2027-01-15T08:00:00Z"

    private var folders: [URL] = []

    override func tearDown() {
        for folder in folders {
            try? FileManager.default.removeItem(at: folder)
        }
        folders = []
        super.tearDown()
    }

    // MARK: Fixtures

    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReplayRecorderTests-\(UUID().uuidString)", isDirectory: true)
        folders.append(folder)
        return folder
    }

    private func makeRecorder(
        directory: URL,
        sessionId: String = "session",
        openSink: @escaping @Sendable (URL) throws -> any ReplaySink = { try FileReplaySink(creatingFileAt: $0) }
    ) -> ReplayRecorder {
        ReplayRecorder(directory: directory, sessionId: sessionId, now: { Self.clock }, openSink: openSink)
    }

    private let info = ReplayRunInfo(
        seed: 42, width: 1024, height: 512, level: 1, biome: "test-biome", startTick: 0, modifiers: 0
    )

    /// Every field differs from `.empty`, and every command case but the
    /// run-control ones appears.
    private let full = InputSnapshot(
        horizontal: -1,
        heldJump: true,
        paintHeld: true,
        paintCell: CellPosition(x: -3, y: 7),
        castHeld: true,
        castAim: CellPosition(x: 40, y: -12),
        brushRadius: 9,
        selectedMaterial: .water,
        explosionBrushSelected: true,
        jump: true,
        paintPressed: true,
        paintPressCell: CellPosition(x: -4, y: -5),
        castPressed: true,
        paintClicks: [
            .init(cell: CellPosition(x: 1, y: 2), material: .lava),
            .init(cell: CellPosition(x: -1, y: -2), material: .empty),
        ],
        paintStrokes: [
            .init(from: CellPosition(x: 0, y: 0), to: CellPosition(x: -8, y: 3), radius: 4, material: .oil),
            .init(from: CellPosition(x: -8, y: 3), to: CellPosition(x: 5, y: -6), radius: 128, material: .ice),
        ],
        fluidActions: [
            .collect(at: CellPosition(x: 1, y: 1)),
            .pour(at: CellPosition(x: -2, y: 2)),
            .throwFlask(at: CellPosition(x: 3, y: -3)),
        ],
        wandSlotDelta: -2,
        craftingActions: [
            .tryCraft,
            .placeInGrid(index: 4, material: .gold),
            .clearGridSlot(index: 8),
            .toggleGrid,
        ],
        runControl: .restart(newSeed: true)
    )

    private let otherRunControls: [RunControlRequest] = [
        .restart(newSeed: false),
        .newRun(seed: DailyWorld.seed, modifiers: [.hardcore, .pacifist]),
        .newRun(seed: nil, modifiers: []),
        .nextLevel,
        .exitSanctuary,
        .purchaseSanctuaryOffer(offerId: "heal"),
    ]

    /// 100 snapshots: `full` first, then a mix of empty, held-only, run-control
    /// and `full` again, so each tick differs from its neighbours.
    private func hundredSnapshots() -> [InputSnapshot] {
        (1...100).map { tick in
            switch tick {
            case 1:
                return full
            case 2...7:
                return InputSnapshot(runControl: otherRunControls[tick - 2])
            case _ where tick % 5 == 0:
                return .empty
            case _ where tick % 7 == 0:
                var snapshot = full
                snapshot.horizontal = Int8(tick % 3) - 1
                snapshot.wandSlotDelta = Int8(tick % 5)
                return snapshot
            default:
                return InputSnapshot(
                    horizontal: Int8(tick % 3) - 1,
                    heldJump: tick.isMultiple(of: 2),
                    brushRadius: UInt8(tick),
                    selectedMaterial: tick.isMultiple(of: 3) ? .solid : .sand
                )
            }
        }
    }

    private func caseIndex(_ request: RunControlRequest) -> Int {
        switch request {
        case .restart: 0
        case .newRun: 1
        case .nextLevel: 2
        case .exitSanctuary: 3
        case .purchaseSanctuaryOffer: 4
        }
    }

    private func readLines(_ url: URL) throws -> [String] {
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(text.isEmpty || text.hasSuffix("\n"))
        return text.split(separator: "\n", omittingEmptySubsequences: false).dropLast().map(String.init)
    }

    private func recordedBytes(
        _ snapshots: [InputSnapshot], runInfo: ReplayRunInfo? = nil
    ) throws -> Data {
        let folder = try makeFolder()
        let recorder = makeRecorder(directory: folder)
        let startInfo = runInfo ?? info
        try recorder.startRecording(runInfo: startInfo)
        for (offset, snapshot) in snapshots.enumerated() {
            XCTAssertTrue(recorder.record(snapshot: snapshot, tick: startInfo.startTick + UInt64(offset) + 1))
        }
        return try Data(contentsOf: recorder.stopRecording())
    }

    // MARK: Recording

    func testReplayRecorder_roundtrip() throws {
        let snapshots = hundredSnapshots()
        let emptyFields = Array(Mirror(reflecting: InputSnapshot.empty).children)
        for index in emptyFields.indices {
            let label = emptyFields[index].label ?? "?"
            XCTAssertTrue(
                snapshots.contains {
                    String(describing: Array(Mirror(reflecting: $0).children)[index].value)
                        != String(describing: emptyFields[index].value)
                },
                "\(label) never differs from .empty"
            )
        }
        XCTAssertEqual(emptyFields.count, 19)
        XCTAssertEqual(Set(snapshots.compactMap(\.runControl).map(caseIndex)), Set(0..<5))

        let folder = try makeFolder()
        let recorder = makeRecorder(directory: folder)
        let url = try recorder.startRecording(runInfo: info)
        for (offset, snapshot) in snapshots.enumerated() {
            XCTAssertTrue(recorder.record(snapshot: snapshot, tick: UInt64(offset + 1)))
        }
        XCTAssertEqual(try recorder.stopRecording(), url)

        let lines = try readLines(url)
        XCTAssertEqual(lines.count, 101)
        struct TickLine: Decodable {
            let tick: UInt64
            let input: InputSnapshot
        }
        for (offset, snapshot) in snapshots.enumerated() {
            let decoded = try JSONDecoder().decode(TickLine.self, from: Data(lines[offset + 1].utf8))
            XCTAssertEqual(decoded.tick, UInt64(offset + 1))
            XCTAssertEqual(decoded.input, snapshot)
        }
    }

    func testReplayRecorder_header() throws {
        struct Header: Decodable {
            struct Size: Decodable {
                let width: Int
                let height: Int
            }

            let version: Int
            let timestamp: String
            let seed: UInt64
            let size: Size
            let level: Int
            let biome: String
            let startTick: UInt64
            let modifiers: UInt16?
        }
        let folder = try makeFolder()
        let recorder = makeRecorder(directory: folder)
        let runInfo = ReplayRunInfo(
            seed: UInt64.max, width: 300, height: 200, level: 3, biome: "ice caves",
            startTick: 900, modifiers: 5
        )
        let url = try recorder.startRecording(runInfo: runInfo)
        try recorder.stopRecording()

        let lines = try readLines(url)
        XCTAssertEqual(lines.count, 1)
        let header = try JSONDecoder().decode(Header.self, from: Data(lines[0].utf8))
        XCTAssertEqual(header.version, 1)
        XCTAssertEqual(header.timestamp, Self.clockText)
        XCTAssertEqual(header.seed, UInt64.max)
        XCTAssertEqual(header.size.width, 300)
        XCTAssertEqual(header.size.height, 200)
        XCTAssertEqual(header.level, 3)
        XCTAssertEqual(header.biome, "ice caves")
        XCTAssertEqual(header.startTick, 900)
        XCTAssertEqual(header.modifiers, 5)
    }

    func testHeaderAndTickLinesMatchGoldenBytes() throws {
        let folder = try makeFolder()
        let recorder = makeRecorder(directory: folder)
        let url = try recorder.startRecording(runInfo: info)
        XCTAssertTrue(recorder.record(snapshot: .empty, tick: 1))
        let complex = InputSnapshot(
            horizontal: -1,
            castAim: CellPosition(x: 3, y: -4),
            fluidActions: [.pour(at: CellPosition(x: 1, y: 2))],
            craftingActions: [.toggleGrid],
            runControl: .restart(newSeed: true)
        )
        XCTAssertTrue(recorder.record(snapshot: complex, tick: 2))
        try recorder.stopRecording()

        let withoutModifiers = try makeFolder()
        let spawnRecorder = makeRecorder(directory: withoutModifiers)
        let spawnURL = try spawnRecorder.startRecording(
            runInfo: ReplayRunInfo(seed: 7, width: 16384, height: 32768, level: 1, biome: "spawn")
        )
        try spawnRecorder.stopRecording()

        let header = #"{"biome":"test-biome","level":1,"modifiers":0,"seed":42,"size":{"height":512,"width":1024},"startTick":0,"timestamp":"2027-01-15T08:00:00Z","version":1}"#
        let empty = #"{"input":{"brushRadius":1,"castHeld":false,"castPressed":false,"craftingActions":[],"explosionBrushSelected":false,"fluidActions":[],"heldJump":false,"horizontal":0,"jump":false,"paintClicks":[],"paintHeld":false,"paintPressed":false,"paintStrokes":[],"selectedMaterial":2,"wandSlotDelta":0},"tick":1}"#
        let complexLine = #"{"input":{"brushRadius":1,"castAim":{"x":3,"y":-4},"castHeld":false,"castPressed":false,"craftingActions":[{"toggleGrid":{}}],"explosionBrushSelected":false,"fluidActions":[{"pour":{"at":{"x":1,"y":2}}}],"heldJump":false,"horizontal":-1,"jump":false,"paintClicks":[],"paintHeld":false,"paintPressed":false,"paintStrokes":[],"runControl":{"restart":{"newSeed":true}},"selectedMaterial":2,"wandSlotDelta":0},"tick":2}"#
        let spawn = #"{"biome":"spawn","level":1,"seed":7,"size":{"height":32768,"width":16384},"startTick":0,"timestamp":"2027-01-15T08:00:00Z","version":1}"#

        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), [header, empty, complexLine].joined(separator: "\n") + "\n")
        XCTAssertEqual(try String(contentsOf: spawnURL, encoding: .utf8), spawn + "\n")
    }

    func testIdenticalInputsProduceIdenticalBytes() throws {
        let snapshots = hundredSnapshots()
        let first = try recordedBytes(snapshots)
        let second = try recordedBytes(snapshots)
        XCTAssertEqual(first, second)
        XCTAssertFalse(first.isEmpty)
    }

    func testModifiersKeyIsOmittedWhenNil() throws {
        let bytes = try recordedBytes(
            [], runInfo: ReplayRunInfo(seed: 1, width: 8, height: 8, level: 1, biome: "x")
        )
        let text = String(decoding: bytes, as: UTF8.self)
        XCTAssertFalse(text.contains("modifiers"))
        let withModifiers = try recordedBytes([], runInfo: ReplayRunInfo(
            seed: 1, width: 8, height: 8, level: 1, biome: "x", modifiers: 0
        ))
        XCTAssertTrue(String(decoding: withModifiers, as: UTF8.self).contains(#""modifiers":0"#))
    }

    func testStartTickOffsetsTheFirstExpectedTick() throws {
        let folder = try makeFolder()
        let recorder = makeRecorder(directory: folder)
        try recorder.startRecording(
            runInfo: ReplayRunInfo(seed: 1, width: 8, height: 8, level: 1, biome: "x", startTick: 500)
        )
        XCTAssertFalse(recorder.record(snapshot: .empty, tick: 500))
        XCTAssertThrowsError(try recorder.stopRecording()) {
            XCTAssertEqual($0 as? ReplayRecorderError, .unexpectedTick(received: 500, expected: 501))
        }
        try recorder.startRecording(
            runInfo: ReplayRunInfo(seed: 1, width: 8, height: 8, level: 1, biome: "x", startTick: 500)
        )
        XCTAssertTrue(recorder.record(snapshot: .empty, tick: 501))
        XCTAssertTrue(recorder.record(snapshot: .empty, tick: 502))
        try recorder.stopRecording()
    }

    func testFilesOfOneRecorderAreNumberedInOrder() throws {
        let folder = try makeFolder()
        let recorder = makeRecorder(directory: folder, sessionId: "abc")
        let first = try recorder.startRecording(runInfo: info)
        try recorder.stopRecording()
        let second = try recorder.startRecording(runInfo: info)
        try recorder.stopRecording()
        XCTAssertEqual(first.lastPathComponent, "abc-000001.jsonl")
        XCTAssertEqual(second.lastPathComponent, "abc-000002.jsonl")
        XCTAssertEqual(first.deletingLastPathComponent().path, folder.path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: second.path))
    }

    func testStartRecordingRefusesASecondRecording() throws {
        let folder = try makeFolder()
        let recorder = makeRecorder(directory: folder)
        try recorder.startRecording(runInfo: info)
        XCTAssertTrue(recorder.isRecording)
        XCTAssertThrowsError(try recorder.startRecording(runInfo: info)) {
            XCTAssertEqual($0 as? ReplayRecorderError, .alreadyRecording)
        }
        XCTAssertTrue(recorder.isRecording)
        XCTAssertTrue(recorder.record(snapshot: .empty, tick: 1))
        try recorder.stopRecording()
        XCTAssertFalse(recorder.isRecording)
    }

    func testStopRecordingWithoutRecordingThrowsNotRecording() throws {
        let recorder = makeRecorder(directory: try makeFolder())
        XCTAssertThrowsError(try recorder.stopRecording()) {
            XCTAssertEqual($0 as? ReplayRecorderError, .notRecording)
        }
    }

    func testRecordWithoutRecordingWritesNothing() throws {
        let folder = try makeFolder()
        let recorder = makeRecorder(directory: folder)
        XCTAssertFalse(recorder.record(snapshot: .empty, tick: 1))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }

    func testRecordRejectsANonConsecutiveTick() throws {
        let folder = try makeFolder()
        let recorder = makeRecorder(directory: folder)
        let url = try recorder.startRecording(runInfo: info)
        XCTAssertTrue(recorder.record(snapshot: .empty, tick: 1))
        XCTAssertFalse(recorder.record(snapshot: .empty, tick: 3))
        XCTAssertFalse(recorder.record(snapshot: .empty, tick: 2), "nothing is written after the error")
        XCTAssertThrowsError(try recorder.stopRecording()) {
            XCTAssertEqual($0 as? ReplayRecorderError, .unexpectedTick(received: 3, expected: 2))
        }
        XCTAssertEqual(try readLines(url).count, 2)
        XCTAssertFalse(recorder.isRecording)
    }

    func testWriteFailureLatchesStopsWritingAndIsReportedByStop() throws {
        let sink = SpySink(failingWrite: 3)
        let recorder = makeRecorder(directory: try makeFolder()) { _ in sink }
        try recorder.startRecording(runInfo: info)
        XCTAssertTrue(recorder.record(snapshot: .empty, tick: 1))
        XCTAssertFalse(recorder.record(snapshot: .empty, tick: 2))
        XCTAssertFalse(recorder.record(snapshot: .empty, tick: 3))
        XCTAssertEqual(sink.writeCount, 3, "no write is attempted after the failure")
        XCTAssertEqual(sink.lines.count, 2)
        XCTAssertThrowsError(try recorder.stopRecording()) {
            guard case .writeFailed(let path, let reason) = $0 as? ReplayRecorderError else {
                return XCTFail("unexpected error \($0)")
            }
            XCTAssertTrue(path.hasSuffix("session-000001.jsonl"))
            XCTAssertTrue(reason.contains("SpyFailure"))
        }
        XCTAssertEqual(sink.closeCount, 1)
        XCTAssertFalse(recorder.isRecording)
    }

    func testCloseFailureIsReportedByStop() throws {
        let sink = SpySink(failingWrite: nil, failsClose: true)
        let recorder = makeRecorder(directory: try makeFolder()) { _ in sink }
        try recorder.startRecording(runInfo: info)
        XCTAssertThrowsError(try recorder.stopRecording()) {
            guard case .writeFailed = $0 as? ReplayRecorderError else {
                return XCTFail("unexpected error \($0)")
            }
        }
        XCTAssertFalse(recorder.isRecording)
    }

    func testHeaderWriteFailureLeavesTheRecorderStopped() throws {
        let failing = SpySink(failingWrite: 1)
        let working = SpySink(failingWrite: nil)
        let sinks = SinkQueue([failing, working])
        let recorder = makeRecorder(directory: try makeFolder()) { _ in sinks.next() }
        XCTAssertThrowsError(try recorder.startRecording(runInfo: info)) {
            guard case .writeFailed = $0 as? ReplayRecorderError else {
                return XCTFail("unexpected error \($0)")
            }
        }
        XCTAssertFalse(recorder.isRecording)
        XCTAssertEqual(failing.closeCount, 1)
        XCTAssertFalse(recorder.record(snapshot: .empty, tick: 1))

        let url = try recorder.startRecording(runInfo: info)
        XCTAssertTrue(recorder.isRecording)
        XCTAssertEqual(url.lastPathComponent, "session-000002.jsonl")
        XCTAssertTrue(recorder.record(snapshot: .empty, tick: 1))
        try recorder.stopRecording()
        XCTAssertEqual(working.lines.count, 2)
    }

    func testOpenFailureIsReportedAndLeavesNoGapInTheNumbering() throws {
        let sinks = SinkQueue([SpySink(failingWrite: nil)])
        let attempts = Counter()
        let recorder = makeRecorder(directory: try makeFolder()) { _ in
            if attempts.increment() == 1 {
                throw SpyFailure()
            }
            return sinks.next()
        }
        XCTAssertThrowsError(try recorder.startRecording(runInfo: info)) {
            guard case .cannotOpen(let path, _) = $0 as? ReplayRecorderError else {
                return XCTFail("unexpected error \($0)")
            }
            XCTAssertTrue(path.hasSuffix("session-000001.jsonl"))
        }
        XCTAssertFalse(recorder.isRecording)
        XCTAssertEqual(try recorder.startRecording(runInfo: info).lastPathComponent, "session-000001.jsonl")
    }

    // MARK: File sink

    func testFileSinkRefusesAnExistingFile() throws {
        let folder = try makeFolder()
        let url = folder.appendingPathComponent("taken.jsonl")
        let first = try FileReplaySink(creatingFileAt: url)
        try first.write(Data("kept\n".utf8))
        XCTAssertThrowsError(try FileReplaySink(creatingFileAt: url)) {
            guard case .cannotOpen(let path, let reason) = $0 as? ReplayRecorderError else {
                return XCTFail("unexpected error \($0)")
            }
            XCTAssertEqual(path, url.path)
            XCTAssertFalse(reason.isEmpty)
        }
        try first.close()
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "kept\n")
    }

    func testFileSinkCreatesMissingFolders() throws {
        let folder = try makeFolder()
        let url = folder.appendingPathComponent("a/b/c.jsonl")
        let sink = try FileReplaySink(creatingFileAt: url)
        try sink.write(Data("x\n".utf8))
        try sink.close()
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "x\n")
    }

    func testFileSinkCloseIsIdempotent() throws {
        let folder = try makeFolder()
        let sink = try FileReplaySink(creatingFileAt: folder.appendingPathComponent("a.jsonl"))
        try sink.close()
        XCTAssertNoThrow(try sink.close())
        XCTAssertThrowsError(try sink.write(Data("late\n".utf8))) {
            guard case .writeFailed = $0 as? ReplayRecorderError else {
                return XCTFail("unexpected error \($0)")
            }
        }
    }

    // MARK: Directory

    func testDefaultDirectoryIsApplicationSupportNoirpxReplays() throws {
        let fileManager = FileManager.default
        let expected = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Noirpx", isDirectory: true)
            .appendingPathComponent("replays", isDirectory: true)
        let directory = try ReplayRecorder.defaultDirectory(environment: [:], fileManager: fileManager)
        XCTAssertEqual(directory.path, expected.path)
        XCTAssertTrue(directory.path.hasSuffix("/Noirpx/replays"))
    }

    func testAbsoluteOverrideIsUsed() throws {
        let directory = try ReplayRecorder.defaultDirectory(
            environment: [ReplayRecorder.directoryEnvironmentKey: "/tmp/noirpx-replays"],
            fileManager: .default
        )
        XCTAssertEqual(directory.path, "/tmp/noirpx-replays")
        XCTAssertEqual(ReplayRecorder.directoryEnvironmentKey, "NOIRPX_REPLAY_DIR")
    }

    func testEmptyOrRelativeOverrideThrowsWithoutFallback() {
        for override in ["", "relative/replays", "~/replays"] {
            XCTAssertThrowsError(try ReplayRecorder.defaultDirectory(
                environment: [ReplayRecorder.directoryEnvironmentKey: override], fileManager: .default
            ), "override \(override)") {
                XCTAssertEqual($0 as? ReplayRecorderError, .invalidDirectoryOverride(override))
            }
        }
    }

    func testLaunchDirectoryIsNilWithoutTheArgument() throws {
        let environment = [ReplayRecorder.directoryEnvironmentKey: "relative"]
        XCTAssertNil(try ReplayRecorder.launchDirectory(
            arguments: ["Noirpx", "--muted"], environment: environment, fileManager: .default
        ))
        XCTAssertEqual(ReplayRecorder.launchArgument, "--record-replay")
    }

    func testLaunchDirectoryResolvesWithTheArgument() throws {
        let environment = [ReplayRecorder.directoryEnvironmentKey: "/tmp/noirpx-replays"]
        let directory = try ReplayRecorder.launchDirectory(
            arguments: ["Noirpx", "--record-replay"], environment: environment, fileManager: .default
        )
        XCTAssertEqual(directory?.path, "/tmp/noirpx-replays")
        XCTAssertThrowsError(try ReplayRecorder.launchDirectory(
            arguments: ["--record-replay"],
            environment: [ReplayRecorder.directoryEnvironmentKey: "relative"],
            fileManager: .default
        )) {
            XCTAssertEqual($0 as? ReplayRecorderError, .invalidDirectoryOverride("relative"))
        }
    }
}

private struct SpyFailure: Error {}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func increment() -> Int {
        lock.lock()
        defer { lock.unlock() }
        value += 1
        return value
    }
}

private final class SinkQueue: @unchecked Sendable {
    private let lock = NSLock()
    private var sinks: [SpySink]

    init(_ sinks: [SpySink]) {
        self.sinks = sinks
    }

    func next() -> SpySink {
        lock.lock()
        defer { lock.unlock() }
        return sinks.removeFirst()
    }
}

/// Keeps what it is given in memory; the `failingWrite`th write (1 is the
/// header) and, when asked, the close throw.
private final class SpySink: ReplaySink, @unchecked Sendable {
    private let lock = NSLock()
    private let failingWrite: Int?
    private let failsClose: Bool
    private var written: [Data] = []
    private var attempts = 0
    private var closes = 0

    init(failingWrite: Int?, failsClose: Bool = false) {
        self.failingWrite = failingWrite
        self.failsClose = failsClose
    }

    var writeCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return attempts
    }

    var lines: [Data] {
        lock.lock()
        defer { lock.unlock() }
        return written
    }

    var closeCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return closes
    }

    func write(_ data: Data) throws {
        lock.lock()
        defer { lock.unlock() }
        attempts += 1
        if attempts == failingWrite {
            throw SpyFailure()
        }
        written.append(data)
    }

    func close() throws {
        lock.lock()
        defer { lock.unlock() }
        closes += 1
        if failsClose {
            throw SpyFailure()
        }
    }
}
