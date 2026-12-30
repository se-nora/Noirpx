import Foundation
import InputAdapters
import SimulationCore
import WorldTestSupport
import XCTest

final class ReplayPlayerTests: XCTestCase {
    private static let clock = Date(timeIntervalSince1970: 1_800_000_000.75)
    private static let clockSeconds = Date(timeIntervalSince1970: 1_800_000_000)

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
            .appendingPathComponent("ReplayPlayerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        folders.append(folder)
        return folder
    }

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

    private func writeFile(_ text: String) throws -> URL {
        let url = try makeFolder().appendingPathComponent("replay.jsonl")
        try Data(text.utf8).write(to: url)
        return url
    }

    private func makeRecorder(directory: URL) -> ReplayRecorder {
        ReplayRecorder(directory: directory, sessionId: "session", now: { Self.clock })
    }

    /// Records `snapshots` as ticks `startTick + 1...` through a real recorder.
    private func record(_ snapshots: [InputSnapshot], runInfo: ReplayRunInfo) throws -> URL {
        let recorder = makeRecorder(directory: try makeFolder())
        try recorder.startRecording(runInfo: runInfo)
        for (offset, snapshot) in snapshots.enumerated() {
            XCTAssertTrue(recorder.record(snapshot: snapshot, tick: runInfo.startTick + UInt64(offset) + 1))
        }
        return try recorder.stopRecording()
    }

    private func headerLine(
        version: Int = 1, startTick: UInt64 = 0, timestamp: String = "2027-01-15T08:00:00Z",
        extra: String = ""
    ) -> String {
        #"{"biome":"b","level":1,"seed":1,"size":{"height":8,"width":8},"startTick":\#(startTick),"timestamp":"\#(timestamp)","version":\#(version)\#(extra)}"#
    }

    private func tickLine(_ tick: UInt64, _ input: String = "{}") -> String {
        #"{"input":\#(input),"tick":\#(tick)}"#
    }

    private func fileText(_ lines: [String]) -> String {
        lines.joined(separator: "\n") + "\n"
    }

    private func assertCorrupted(
        _ error: any Error, path: String, line: Int, _ message: String = "",
        file: StaticString = #filePath, testLine: UInt = #line
    ) {
        guard case ReplayError.corrupted(let errorPath, let errorLine, let reason) = error else {
            XCTFail("\(message): expected corrupted, got \(error)", file: file, line: testLine)
            return
        }
        XCTAssertEqual(errorPath, path, message, file: file, line: testLine)
        XCTAssertEqual(errorLine, line, message, file: file, line: testLine)
        XCTAssertFalse(reason.isEmpty, message, file: file, line: testLine)
    }

    private func assertStopped(
        _ player: ReplayPlayer, _ message: String = "", file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertFalse(player.isPlaying, message, file: file, line: line)
        XCTAssertNil(player.header, message, file: file, line: line)
        XCTAssertThrowsError(try player.nextSnapshot(), message, file: file, line: line) {
            XCTAssertEqual($0 as? ReplayError, .notPlaying, message, file: file, line: line)
        }
    }

    // MARK: Roundtrip

    func testReplayPlayer_roundtrip() throws {
        var unclamped = InputSnapshot()
        unclamped.horizontal = 5
        unclamped.brushRadius = 0
        let files: [(info: ReplayRunInfo, snapshots: [InputSnapshot])] = [
            (
                ReplayRunInfo(
                    seed: UInt64.max, width: 300, height: 200, level: 3, biome: "ice caves",
                    startTick: 900, modifiers: 5
                ),
                [
                    full, .empty, unclamped,
                    InputSnapshot(runControl: .newRun(seed: DailyWorld.seed, modifiers: [.hardcore])),
                ]
            ),
            (
                ReplayRunInfo(seed: 9_007_199_254_740_993, width: 8, height: 8, level: 1, biome: "x"),
                [full]
            ),
        ]

        for (info, snapshots) in files {
            let url = try record(snapshots, runInfo: info)
            let player = ReplayPlayer()
            let header = try player.startPlayback(url: url)

            XCTAssertEqual(player.header, header)
            XCTAssertTrue(player.isPlaying)
            XCTAssertEqual(header.version, 1)
            XCTAssertEqual(header.timestamp, Self.clockSeconds)
            XCTAssertEqual(header.runInfo, info)
            XCTAssertEqual(header.seed, info.seed)
            XCTAssertEqual(header.width, info.width)
            XCTAssertEqual(header.height, info.height)
            XCTAssertEqual(header.level, info.level)
            XCTAssertEqual(header.biome, info.biome)
            XCTAssertEqual(header.startTick, info.startTick)
            XCTAssertEqual(header.modifiers, info.modifiers)

            for (offset, expected) in snapshots.enumerated() {
                XCTAssertEqual(try player.nextSnapshot(), expected, "snapshot \(offset)")
            }
            XCTAssertNil(try player.nextSnapshot())
            assertStopped(player, "after the end of the file")
        }
    }

    // MARK: Errors

    func testReplayPlayer_errors() throws {
        let player = ReplayPlayer()

        // Start errors: the player stays stopped.
        let missing = try makeFolder().appendingPathComponent("missing.jsonl")
        XCTAssertThrowsError(try player.startPlayback(url: missing)) {
            XCTAssertEqual($0 as? ReplayError, .notFound(path: missing.path))
        }
        assertStopped(player, "missing file")

        let folder = try makeFolder()
        XCTAssertThrowsError(try player.startPlayback(url: folder)) { error in
            guard case ReplayError.cannotRead(let path, let reason) = error else {
                return XCTFail("expected cannotRead, got \(error)")
            }
            XCTAssertEqual(path, folder.path)
            XCTAssertFalse(reason.isEmpty)
        }
        assertStopped(player, "a folder")

        let corruptedHeaders: [(name: String, text: String)] = [
            ("empty file", ""),
            ("header without a newline", headerLine()),
            ("garbage", "garbage\n"),
            ("header without seed", #"{"biome":"b","level":1,"size":{"height":8,"width":8},"startTick":0,"timestamp":"2027-01-15T08:00:00Z","version":1}"# + "\n"),
            ("bad timestamp", headerLine(timestamp: "yesterday") + "\n"),
            ("version not a number", #"{"version":"1"}"# + "\n"),
        ]
        for (name, text) in corruptedHeaders {
            let url = try writeFile(text)
            XCTAssertThrowsError(try player.startPlayback(url: url), name) {
                self.assertCorrupted($0, path: url.path, line: 1, name)
            }
            assertStopped(player, name)
        }

        let futureVersion = try writeFile(#"{"version":2}"# + "\n")
        XCTAssertThrowsError(try player.startPlayback(url: futureVersion)) {
            XCTAssertEqual($0 as? ReplayError, .unsupportedVersion(path: futureVersion.path, version: 2))
        }
        assertStopped(player, "version 2")

        // Tick errors: the lines before the bad one come back, then the bad
        // one throws at its line and ends playback.
        let tickCases: [(name: String, lines: [String], good: Int, line: Int)] = [
            ("not json", [tickLine(1), "not json"], 1, 3),
            ("tick gap", [tickLine(1), tickLine(3)], 1, 3),
            ("tick repeated", [tickLine(1), tickLine(1)], 1, 3),
            ("first tick is 2", [tickLine(2)], 0, 2),
            ("no input", [#"{"tick":1}"#], 0, 2),
            ("wrong input type", [tickLine(1, #"{"heldJump":"yes"}"#)], 0, 2),
            ("blank line", [""], 0, 2),
        ]
        for (name, lines, good, line) in tickCases {
            let url = try writeFile(fileText([headerLine()] + lines))
            try player.startPlayback(url: url)
            for _ in 0..<good {
                XCTAssertNotNil(try player.nextSnapshot(), name)
            }
            XCTAssertThrowsError(try player.nextSnapshot(), name) {
                self.assertCorrupted($0, path: url.path, line: line, name)
            }
            assertStopped(player, name)
        }
    }

    func testReplayPlayer_truncatedLastLineIsIgnored() throws {
        let text = fileText([headerLine(), tickLine(1)]) + #"{"input":{},"tick":2}"#
        let player = ReplayPlayer()
        try player.startPlayback(url: try writeFile(text))

        XCTAssertEqual(try player.nextSnapshot(), .empty)
        XCTAssertNil(try player.nextSnapshot())
        XCTAssertNil(player.header)
    }

    func testReplayPlayer_headerOnlyHasNoSnapshots() throws {
        let player = ReplayPlayer()
        try player.startPlayback(url: try writeFile(fileText([headerLine()])))

        XCTAssertTrue(player.isPlaying)
        XCTAssertNil(try player.nextSnapshot())
        assertStopped(player)
    }

    // MARK: Compatibility

    func testReplayPlayer_ignoresUnknownKeys() throws {
        let text = fileText([
            headerLine(extra: #","future":1"#),
            #"{"extra":true,"input":{"newField":[1],"horizontal":1},"tick":1}"#,
        ])
        let player = ReplayPlayer()
        try player.startPlayback(url: try writeFile(text))

        XCTAssertEqual(try player.nextSnapshot(), InputSnapshot(horizontal: 1))
    }

    func testReplayPlayer_missingInputKeysTakeEmptyValues() throws {
        let text = fileText([
            headerLine(),
            tickLine(1),
            tickLine(2, #"{"horizontal":-1,"castAim":null,"jump":null}"#),
        ])
        let player = ReplayPlayer()
        try player.startPlayback(url: try writeFile(text))

        XCTAssertEqual(try player.nextSnapshot(), .empty)
        XCTAssertEqual(try player.nextSnapshot(), InputSnapshot(horizontal: -1))
    }

    // MARK: Lifecycle

    func testReplayPlayer_startWhilePlayingStopAndRestart() throws {
        let urlA = try record([full, .empty], runInfo: ReplayRunInfo(seed: 1, width: 8, height: 8, level: 1, biome: "a"))
        let urlB = try record(
            [.empty, full], runInfo: ReplayRunInfo(seed: 2, width: 16, height: 16, level: 2, biome: "b")
        )
        let player = ReplayPlayer()

        XCTAssertThrowsError(try player.startPlayback(url: urlA.appendingPathExtension("missing"))) {
            XCTAssertEqual($0 as? ReplayError, .notFound(path: urlA.appendingPathExtension("missing").path))
        }
        assertStopped(player, "after a failed start")

        let headerA = try player.startPlayback(url: urlA)
        XCTAssertThrowsError(try player.startPlayback(url: urlB)) {
            XCTAssertEqual($0 as? ReplayError, .alreadyPlaying)
        }
        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(player.header, headerA)
        XCTAssertEqual(try player.nextSnapshot(), full)

        player.stopPlayback()
        XCTAssertFalse(player.isPlaying)
        XCTAssertNil(player.header)
        player.stopPlayback()
        XCTAssertFalse(player.isPlaying)
        XCTAssertThrowsError(try player.nextSnapshot()) {
            XCTAssertEqual($0 as? ReplayError, .notPlaying)
        }

        let headerB = try player.startPlayback(url: urlB)
        XCTAssertEqual(headerB.seed, 2)
        XCTAssertEqual(headerB.biome, "b")
        XCTAssertEqual(try player.nextSnapshot(), .empty)
        player.stopPlayback()

        XCTAssertEqual(try player.startPlayback(url: urlA), headerA)
        XCTAssertEqual(try player.nextSnapshot(), full)
    }

    // MARK: Replaying a run

    private struct Observation: Equatable {
        let digest: UInt64
        let position: CellPosition
        let health: Int
        let outcome: CaveRun.Outcome

        init(_ run: CaveRun) {
            digest = run.simulation.snapshot.digest
            position = run.character.position
            health = run.health
            outcome = run.outcome
        }
    }

    /// 40 snapshots of a path: left on ticks 1-7, right on 20-30, a jump on
    /// tick 12 held through 16. A paint click on tick 5 is carried by the
    /// file but `CaveRun` does not apply it.
    private func scriptedSnapshots() -> [InputSnapshot] {
        (1...40).map { tick in
            var snapshot = InputSnapshot()
            switch tick {
            case 1...7: snapshot.horizontal = -1
            case 20...30: snapshot.horizontal = 1
            default: break
            }
            snapshot.jump = tick == 12
            snapshot.heldJump = (12...16).contains(tick)
            if tick == 5 {
                snapshot.paintClicks = [.init(cell: CellPosition(x: 0, y: 0), material: .lava)]
            }
            return snapshot
        }
    }

    /// A run started from a file's header alone.
    private func makeRun(from header: ReplayHeader) throws -> CaveRun {
        try CaveRun(
            seed: header.seed, width: header.width, height: header.height, level: header.level,
            modifiers: RunModifiers(rawValue: header.modifiers ?? 0)
        )
    }

    /// Records a cave run (run A), starts run B from the header and plays the
    /// file into it: both must match on every tick. Run C, started the same
    /// way and driven by empty input, must not, so a player that returned
    /// `.empty` would fail.
    ///
    /// 256x128, because a run can fall out of bounds at 128x64
    /// (`CaveRunTests.testDeterministicReplayQuick_128x64`).
    func testReplayPlayer_replaysACaveRunTickForTick() throws {
        let snapshots = scriptedSnapshots()

        var runA = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let recorder = makeRecorder(directory: try makeFolder())
        try recorder.startRecording(runInfo: ReplayRunInfo(
            seed: runA.seed, width: runA.size.width, height: runA.size.height, level: runA.level,
            biome: runA.biomeName, modifiers: runA.modifiers.rawValue
        ))
        var observationsA: [Observation] = []
        for (offset, snapshot) in snapshots.enumerated() {
            try runA.advance(input: snapshot.characterInput)
            XCTAssertTrue(recorder.record(snapshot: snapshot, tick: UInt64(offset) + 1))
            observationsA.append(Observation(runA))
        }
        let url = try recorder.stopRecording()
        XCTAssertEqual(runA.outcome, .playing)

        let player = ReplayPlayer()
        let header = try player.startPlayback(url: url)
        var runB = try makeRun(from: header)
        XCTAssertEqual(header.biome, runB.biomeName)
        XCTAssertEqual(runB.size, runA.size)
        var observationsB: [Observation] = []
        while let snapshot = try player.nextSnapshot() {
            try runB.advance(input: snapshot.characterInput)
            observationsB.append(Observation(runB))
        }

        var runC = try makeRun(from: header)
        var observationsC: [Observation] = []
        for _ in snapshots {
            try runC.advance(input: InputSnapshot.empty.characterInput)
            observationsC.append(Observation(runC))
        }

        XCTAssertEqual(observationsA.count, 40)
        XCTAssertEqual(observationsB.count, 40)
        XCTAssertEqual(observationsC.count, 40)
        XCTAssertEqual(observationsB, observationsA)
        XCTAssertGreaterThan(Set(observationsA.map(\.position)).count, 1)
        XCTAssertNotEqual(observationsC.map(\.position), observationsA.map(\.position))
        XCTAssertFalse(player.isPlaying)
    }

    // MARK: Replaying a long varied run

    private static let tickCount = 750
    private static let scriptPeriod = 600
    private static let longRunSeed = DailyWorld.seed

    /// Pure function of `tick` (1-based). Phase = (tick - 1) % scriptPeriod:
    /// 0-119 walk right, 120-179 idle, 180-299 walk left, 300-359 idle,
    /// 360 jump tap (one tick), 361-399 idle, 400-469 levitation (jump on
    /// the first tick, heldJump throughout), 470-499 idle, 500-539 walk right
    /// then 540-579 walk left holding jump, 580-599 idle.
    private func variedSnapshot(tick: Int) -> InputSnapshot {
        let phase = (tick - 1) % Self.scriptPeriod
        var snapshot = InputSnapshot()
        switch phase {
        case 0..<120: snapshot.horizontal = 1
        case 180..<300: snapshot.horizontal = -1
        case 500..<540: snapshot.horizontal = 1
        case 540..<580: snapshot.horizontal = -1
        default: break
        }
        snapshot.jump = phase == 360 || phase == 400
        snapshot.heldJump = (400..<470).contains(phase) || (500..<580).contains(phase)
        return snapshot
    }

    /// Paints a floor and a clear hall over the script's walk, on the run's
    /// first tick: in some worlds the cave is too low to jump where the script
    /// jumps.
    private func clearHall(in run: inout CaveRun) throws {
        let start = run.character.position
        let left = start.x - 10, right = start.x + 130
        try run.enqueuePaintStroke(from: CellPosition(x: left, y: start.y - 4),
                                   to: CellPosition(x: right, y: start.y - 4), radius: 4, material: .solid)
        try run.enqueuePaintStroke(from: CellPosition(x: left, y: start.y + 19),
                                   to: CellPosition(x: right, y: start.y + 19), radius: 20, material: .empty)
    }

    /// Records `tickCount` varied ticks of a cave run (run A), plays the file
    /// into a run started from its header (run B) and compares every tick.
    /// Then the same file must fail to reproduce A when the input is altered
    /// at tick 60 or the seed differs, so a player that ignored its input
    /// would fail.
    ///
    /// Script and seed: `variedSnapshot(tick:)` with period 600 and the daily
    /// seed at 256x128, every run with the same `clearHall(in:)`; the levitation window is phases 400-469 of each period.
    ///
    /// Deviation: the scope asks for 1800-3600 ticks, but 1800 ticks measured
    /// 3.39 s (3.1 s at 1200 and at 900) against the 3 s default-tier budget,
    /// so `tickCount` is 750 (about 2 s), which still covers one full script
    /// period and the tick-60..180 divergence window.
    func testReplayPlayer_replaysVariedScriptBitIdenticallyAndDiverges() throws {
        let tickCount = Self.tickCount
        let seed = Self.longRunSeed
        let alteredTick = 60
        XCTAssertNotEqual(variedSnapshot(tick: alteredTick).characterInput.horizontal, 0)

        var runA = try CaveRun(seed: seed, width: 256, height: 128)
        try clearHall(in: &runA)
        let recorder = makeRecorder(directory: try makeFolder())
        try recorder.startRecording(runInfo: ReplayRunInfo(
            seed: runA.seed, width: runA.size.width, height: runA.size.height, level: runA.level,
            biome: runA.biomeName, modifiers: runA.modifiers.rawValue
        ))
        var observationsA: [Observation] = []
        var levitationEnergiesA: [Int] = []
        for tick in 1...tickCount {
            let snapshot = variedSnapshot(tick: tick)
            XCTAssertTrue(recorder.record(snapshot: snapshot, tick: UInt64(tick)))
            try runA.advance(input: snapshot.characterInput)
            observationsA.append(Observation(runA))
            levitationEnergiesA.append(runA.character.levitationEnergy)
        }
        let url = try recorder.stopRecording()

        // Coverage pins: the run stays alive, moves in x and y, and levitates.
        XCTAssertEqual(observationsA.count, tickCount)
        let firstNotPlaying = observationsA.firstIndex { $0.outcome != .playing }.map { "tick \($0 + 1): \(observationsA[$0])" }
        XCTAssertEqual(runA.outcome, .playing, "first non-playing observation: \(firstNotPlaying ?? "none")")
        XCTAssertGreaterThanOrEqual(Set(observationsA.map(\.position.x)).count, 10)
        XCTAssertGreaterThan(Set(observationsA.map(\.position.y)).count, 1)
        let levitationStart = 400 // tick before the first levitation tick (phase 400 is tick 401)
        let levitationTicks = (levitationStart + 1)...(levitationStart + 70)
        let startY = observationsA[levitationStart - 1].position.y
        let peakY = levitationTicks.map { observationsA[$0 - 1].position.y }.max() ?? startY
        XCTAssertGreaterThan(peakY, startY, "jump at tick \(levitationStart + 1) did not rise within \(levitationTicks)")
        // Energy drains only while heldJump levitates in the air, so a drop below
        // its pre-window value proves levitation ran (the jump tap alone cannot).
        let energyBefore = levitationEnergiesA[levitationStart - 1]
        let lowestEnergy = levitationTicks.map { levitationEnergiesA[$0 - 1] }.min() ?? energyBefore
        XCTAssertLessThan(lowestEnergy, energyBefore, "levitation energy never dropped below \(energyBefore) in ticks \(levitationTicks)")

        // Run B: the same file replayed into a run built from the header.
        let player = ReplayPlayer()
        let header = try player.startPlayback(url: url)
        XCTAssertEqual(header.seed, seed)
        XCTAssertEqual(header.startTick, 0)
        var runB = try makeRun(from: header)
        try clearHall(in: &runB)
        var observationsB: [Observation] = []
        while let snapshot = try player.nextSnapshot() {
            try runB.advance(input: snapshot.characterInput)
            observationsB.append(Observation(runB))
        }
        XCTAssertEqual(observationsB.count, tickCount)
        let firstMismatch = zip(observationsA, observationsB).enumerated().first { $0.element.0 != $0.element.1 }
        if let (index, pair) = firstMismatch {
            XCTFail("replay differs from the recorded run at tick \(index + 1): \(pair.0) vs \(pair.1)")
        }
        XCTAssertFalse(player.isPlaying)

        // Altered input: the horizontal direction flipped at tick 60.
        let alteredPlayer = ReplayPlayer()
        _ = try alteredPlayer.startPlayback(url: url)
        var alteredRun = try makeRun(from: header)
        try clearHall(in: &alteredRun)
        var alteredDivergence: Int?
        var tick = 0
        while let snapshot = try alteredPlayer.nextSnapshot(), alteredDivergence == nil, tick < alteredTick + 120 {
            tick += 1
            let recorded = snapshot.characterInput
            let input = tick == alteredTick
                ? CharacterInput(horizontal: -recorded.horizontal, jump: recorded.jump, heldJump: recorded.heldJump)
                : recorded
            if tick == alteredTick {
                XCTAssertNotEqual(input, recorded)
            }
            try alteredRun.advance(input: input)
            let observation = Observation(alteredRun)
            if observation.digest != observationsA[tick - 1].digest
                || observation.position != observationsA[tick - 1].position {
                alteredDivergence = tick
            }
        }
        alteredPlayer.stopPlayback()
        let divergedAt = try XCTUnwrap(alteredDivergence, "altered input never diverged within \(alteredTick + 120) ticks")
        XCTAssertGreaterThanOrEqual(divergedAt, alteredTick, "ticks before the altered input must match")

        // Different seed: the world itself differs, so the digest differs within 5 ticks.
        let otherPlayer = ReplayPlayer()
        _ = try otherPlayer.startPlayback(url: url)
        var otherRun = try CaveRun(
            seed: DailyWorld.seeds[1], width: header.width, height: header.height, level: header.level,
            modifiers: RunModifiers(rawValue: header.modifiers ?? 0)
        )
        try clearHall(in: &otherRun)
        var otherDivergence: Int?
        var otherTick = 0
        while let snapshot = try otherPlayer.nextSnapshot(), otherDivergence == nil, otherTick < 5 {
            otherTick += 1
            try otherRun.advance(input: snapshot.characterInput)
            if Observation(otherRun).digest != observationsA[otherTick - 1].digest {
                otherDivergence = otherTick
            }
        }
        otherPlayer.stopPlayback()
        XCTAssertNotNil(otherDivergence, "a different seed kept the digest for 5 ticks")
    }
}
