import Foundation
import SimulationCore
import XCTest

/// The seeds of every world the tests generate. They come from one starting
/// seed, drawn from the current UTC day, so the tests cover new worlds each day
/// and the same ones all day long. A failure in a process that used them names
/// the starting seed. A seed that breaks a test shows a defect to fix, in the
/// game or in what the test assumes about a world; it is never replaced by one
/// that passes.
public enum DailyWorld {
    /// Set to a logged starting seed to generate its worlds again.
    public static let startingSeedVariable = "NOIRPX_WORLD_SEED"

    /// The world of a test that needs one: the starting seed itself.
    public static let seed: UInt64 = {
        let seed = startingSeed()
        // Written before any world exists, to unbuffered stderr, so that a crash
        // while generating one still leaves the seed in the log.
        FailureLog.shared.start(seed: seed)
        return seed
    }()

    /// The worlds of a test that compares or sweeps several: the starting seed
    /// and four drawn from it.
    public static let seeds: [UInt64] = {
        var random = SplitMix64(seed: seed)
        return [seed] + (1..<5).map { _ in random.next() }
    }()

    /// The worlds of a test that needs a creature near the start: about one
    /// world in fifty plans none in the chunks a run simulates from its spawn
    /// pad. `seeds` up to and including the first that plans one, so the
    /// starting seed is always tested; the test expects creatures in the last.
    public static let seedsThroughStartCreatures: [UInt64] = {
        let first = seeds.firstIndex(where: plansCreaturesAtSpawnPad) ?? seeds.count - 1
        return Array(seeds[...first])
    }()

    private static func plansCreaturesAtSpawnPad(seed: UInt64) -> Bool {
        let generator = StreamedWorldGenerator(seed: seed)
        guard let start = try? StreamedRun.startPosition(.spawnPad, generator: generator) else {
            preconditionFailure("seed \(seed) has no spawn pad start")
        }
        let focus = StreamedRun.focus(forCameraCenter: FixtureCharacter(position: start).cameraCenter)
        return StreamedWorld.chunkWindow(around: focus, radius: StreamedWorld.simulatedRadius).positions
            .contains { !generator.creatureSpawns(in: $0).isEmpty }
    }

    private static func startingSeed() -> UInt64 {
        guard let text = ProcessInfo.processInfo.environment[startingSeedVariable] else {
            return DailySeed.seed(for: Date())
        }
        guard let seed = UInt64(text) else {
            fatalError("\(startingSeedVariable) is not an unsigned 64-bit integer: \(text)")
        }
        return seed
    }
}

/// Writes the starting seed when it is first used and after every failed test.
private final class FailureLog: NSObject, XCTestObservation, @unchecked Sendable {
    static let shared = FailureLog()
    private var hint = ""

    /// Called once, before any reader of `hint` is registered.
    func start(seed: UInt64) {
        hint = "starting seed \(seed), replay with \(DailyWorld.startingSeedVariable)=\(seed)"
        write("Daily worlds: \(hint)")
        // XCTest reads its observers on the main thread.
        if Thread.isMainThread {
            XCTestObservationCenter.shared.addTestObserver(self)
        } else {
            DispatchQueue.main.async { XCTestObservationCenter.shared.addTestObserver(self) }
        }
    }

    func testCaseDidFinish(_ testCase: XCTestCase) {
        guard let run = testCase.testRun, !run.hasSucceeded else { return }
        write("\(testCase.name) failed in a process with daily worlds: \(hint)")
    }

    private func write(_ line: String) {
        FileHandle.standardError.write(Data("\(line)\n".utf8))
    }
}
