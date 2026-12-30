@testable import SandboxScenarios
import GamePresentation
import SimulationCore
import XCTest

/// Builds small valid streamed-run scenarios that a test then breaks in one field.
enum StreamedSandboxFixture {
    static func scenario(durationTicks: Int = 40,
                         start: StreamedRun.Start = .spawnPad,
                         cameraLongEdgeCells: Int = 160,
                         inputs: [SandboxInput] = [SandboxInput(tick: 0, action: .move(1))]) -> SandboxScenario {
        SandboxScenario(id: "streamed-fixture", title: "Streamed fixture", summary: "A small valid streamed run.",
                        durationTicks: durationTicks, durationRationale: "Forty ticks walk off the spawn pad.",
                        seed: 1, start: start, cameraLongEdgeCells: cameraLongEdgeCells, inputs: inputs)
    }
}

final class StreamedSandboxRunnerTests: XCTestCase {
    private func assertRejects(_ scenario: SandboxScenario, _ expected: SandboxError,
                               file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try scenario.validate(), file: file, line: line) { error in
            XCTAssertEqual(error as? SandboxError, expected, file: file, line: line)
        }
        XCTAssertThrowsError(try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera()),
                             file: file, line: line) { error in
            XCTAssertEqual(error as? SandboxError, expected, file: file, line: line)
        }
    }

    func testTwoFreshRunnersMatchFingerprintAndDigest() throws {
        let scenario = StreamedSandboxFixture.scenario()
        var first = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        var second = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        let spawn = first.run.character.position
        while !first.isFinished {
            try first.step()
            try second.step()
            XCTAssertEqual(first.run.snapshot.digest, second.run.snapshot.digest, "tick \(first.tick)")
        }
        XCTAssertTrue(second.isFinished)
        XCTAssertEqual(first.tick, scenario.durationTicks)
        XCTAssertEqual(first.run.currentTick, second.run.currentTick)
        XCTAssertEqual(first.run.character, second.run.character)
        XCTAssertEqual(first.installsAfterStart, second.installsAfterStart)
        XCTAssertEqual(first.fingerprint, second.fingerprint)
        XCTAssertEqual(try scenario.endStateFingerprint(streamedResidency: StreamedRunCamera()), first.fingerprint)
        XCTAssertNotEqual(first.run.character.position, spawn, "the held move walks the character")
    }

    /// Every streamed showcase but the fall death, the creature encounter and
    /// the fall-then-hazard ends its time box alive and unhurt.
    func testOtherStreamedShowcasesEndAliveAtFullHealth() throws {
        let scenarios = SandboxCatalog.all.filter {
            $0.runKind == .streamed && $0.id != SandboxScenario.streamedFallDeath.id
                && $0.id != SandboxScenario.streamedCreatureEncounter.id
                && $0.id != SandboxScenario.streamedFallThenHazard.id
                && $0.id != SandboxScenario.streamedRangedCreatureShot.id
        }
        XCTAssertGreaterThanOrEqual(scenarios.count, 3)
        for scenario in scenarios {
            var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
            while !runner.isFinished {
                try runner.step()
            }
            XCTAssertEqual(runner.run.vitals.outcome, .playing, scenario.id)
            XCTAssertEqual(runner.run.vitals.healthThousandths, PlayerVitals.baseMaxHealth * 1000, scenario.id)
        }
    }

    func testStreamedRejectsPaintAndCastWand() {
        let rejected: [SandboxAction] = [
            .paint(.sand, SandboxRect(x: 0, y: -10, width: 1, height: 1)),
            .paintedBlast(center: CellPosition(x: 0, y: -10), radius: 2),
            .castWand(aim: CellPosition(x: 0, y: -10)),
        ]
        for action in rejected {
            let inputs = [SandboxInput(tick: 0, action: .move(1)), SandboxInput(tick: 3, action: action)]
            assertRejects(StreamedSandboxFixture.scenario(inputs: inputs), .actionNotSupportedInStreamedRun(tick: 3))
        }
    }

    /// A streamed cast needs a spell that flies, aimed inside the streamed
    /// world; it has no loadout to check against.
    func testStreamedCastValidatesAimAndSpell() throws {
        func scenario(_ action: SandboxAction) -> SandboxScenario {
            StreamedSandboxFixture.scenario(inputs: [SandboxInput(tick: 3, action: action)])
        }
        let inside = CellPosition(x: 0, y: -10)
        assertRejects(scenario(.cast(spell: "firebolt", aim: CellPosition(x: -1, y: -10))), .aimOutsideWorld(tick: 3))
        assertRejects(scenario(.cast(spell: "firebolt", aim: CellPosition(x: 0, y: 0))), .aimOutsideWorld(tick: 3))
        assertRejects(scenario(.cast(spell: "no-such-spell", aim: inside)), .spellNotCastable("no-such-spell"))
        assertRejects(scenario(.cast(spell: "trigger", aim: inside)), .spellNotCastable("trigger"))
        XCTAssertNoThrow(try scenario(.cast(spell: "firebolt", aim: inside)).validate())
    }

    /// A cast fires the spell from the character's body center: the next
    /// step's snapshot holds the player's projectile.
    func testStreamedCastSpawnsAPlayerProjectile() throws {
        let aim = CellPosition(x: StreamedWorld.worldCells.maxX, y: -60)
        let scenario = StreamedSandboxFixture.scenario(inputs: [SandboxInput(tick: 1, action: .cast(spell: "firebolt", aim: aim))])
        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        try runner.step()
        XCTAssertTrue(runner.run.snapshot.projectiles.isEmpty)
        try runner.step()
        XCTAssertEqual(runner.run.snapshot.projectiles.map(\.blueprintId), ["firebolt"])
    }

    func testStreamedRejectsInvalidStart() throws {
        let invalid: [StreamedRun.Start] = [
            .corridor(depth: 79), .corridor(depth: 32_001),
            .gallery(band: -1), .gallery(band: StreamedWorldGenerator.bandCount),
        ]
        for start in invalid {
            assertRejects(StreamedSandboxFixture.scenario(start: start), .invalidStreamedStart(start))
        }
        let accepted: [StreamedRun.Start] = [
            .spawnPad, .corridor(depth: 80), .corridor(depth: 32_000),
            .gallery(band: 0), .gallery(band: StreamedWorldGenerator.bandCount - 1),
        ]
        for start in accepted {
            XCTAssertNoThrow(try StreamedSandboxFixture.scenario(start: start).validate(), "\(start)")
        }
    }

    func testStreamedRejectsCameraOutsideRange() throws {
        for cells in [15, StreamedRun.viewEdgeCells + 1] {
            assertRejects(StreamedSandboxFixture.scenario(cameraLongEdgeCells: cells), .invalidCamera)
        }
        for cells in [16, StreamedRun.viewEdgeCells] {
            try StreamedSandboxFixture.scenario(cameraLongEdgeCells: cells).validate()
        }
    }

    func testStreamedRejectsMoveOutsideRangeAndInputOutsideTimeBox() {
        for value in [-2, 2] {
            assertRejects(StreamedSandboxFixture.scenario(inputs: [SandboxInput(tick: 5, action: .move(value))]),
                          .invalidMove(tick: 5, value: value))
        }
        for tick in [-1, 40] {
            assertRejects(StreamedSandboxFixture.scenario(inputs: [SandboxInput(tick: tick, action: .jump)]),
                          .inputOutsideTimeBox(tick: tick, durationTicks: 40))
        }
    }

    /// The run kind is checked before validation, so even an otherwise invalid
    /// streamed scenario fails with `wrongRunKind`.
    func testCaveRunnerRejectsStreamedScenario() {
        for scenario in [StreamedSandboxFixture.scenario(), StreamedSandboxFixture.scenario(durationTicks: 0)] {
            XCTAssertThrowsError(try SandboxRunner(scenario: scenario)) { error in
                XCTAssertEqual(error as? SandboxError, .wrongRunKind(id: "streamed-fixture", actual: .streamed))
            }
        }
    }

    func testStreamedRunnerRejectsCaveScenario() {
        for scenario in [SandboxFixture.scenario(), SandboxFixture.scenario(durationTicks: 0)] {
            XCTAssertThrowsError(try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())) { error in
                XCTAssertEqual(error as? SandboxError, .wrongRunKind(id: "fixture", actual: .cave))
            }
        }
    }

    func testStepPastTimeBoxThrowsAlreadyFinished() throws {
        var runner = try StreamedSandboxRunner(scenario: StreamedSandboxFixture.scenario(durationTicks: 2), residency: StreamedRunCamera())
        XCTAssertEqual(runner.tick, 0)
        XCTAssertFalse(runner.isFinished)
        try runner.step()
        try runner.step()
        XCTAssertTrue(runner.isFinished)
        let finished = runner.fingerprint
        XCTAssertThrowsError(try runner.step()) { error in
            XCTAssertEqual(error as? SandboxError, .alreadyFinished)
        }
        XCTAssertEqual(runner.tick, 2)
        XCTAssertEqual(runner.fingerprint, finished, "a rejected step changes nothing")
    }

    func testCaveInitKeepsFieldsInCave() throws {
        let scenario = SandboxFixture.scenario()
        XCTAssertEqual(scenario.runKind, .cave)
        XCTAssertNil(scenario.streamed)
        let cave = try XCTUnwrap(scenario.cave)
        XCTAssertEqual(scenario.world, .cave(cave))
        XCTAssertEqual(cave.worldWidth, 32)
        XCTAssertEqual(cave.worldHeight, 32)
        XCTAssertEqual(cave.layout, SandboxLayout(shapes: [SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 30, height: 5))],
                                                  player: CellPosition(x: 10, y: 6)))
        XCTAssertEqual(cave.camera, SandboxCamera(center: CellPosition(x: 16, y: 16), longEdgeCells: 32))
        XCTAssertEqual(try SandboxRunner(scenario: scenario).cave, cave)

        let streamedScenario = StreamedSandboxFixture.scenario()
        XCTAssertEqual(streamedScenario.runKind, .streamed)
        XCTAssertNil(streamedScenario.cave)
        XCTAssertFalse(streamedScenario.showsPlayerHealth)
        XCTAssertEqual(streamedScenario.streamed, SandboxStreamedWorld(start: .spawnPad, cameraLongEdgeCells: 160))
        XCTAssertEqual(try StreamedSandboxRunner(scenario: streamedScenario, residency: StreamedRunCamera()).streamed, streamedScenario.streamed)
    }
}
