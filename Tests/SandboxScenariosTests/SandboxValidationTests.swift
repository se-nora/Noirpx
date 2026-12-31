import Foundation
@testable import SandboxScenarios
import SimulationCore
import XCTest

/// Builds small valid scenarios that a test then breaks in exactly one field.
enum SandboxFixture {
    static func scenario(id: String = "fixture",
                         title: String = "Fixture",
                         summary: String = "A small valid scenario.",
                         durationTicks: Int = 10,
                         durationRationale: String = "Ten ticks cover the scripted inputs.",
                         worldWidth: Int = 32,
                         worldHeight: Int = 32,
                         shapes: [SandboxShape] = [SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 30, height: 5))],
                         player: CellPosition = CellPosition(x: 10, y: 6),
                         creatures: [SandboxCreature] = [],
                         spells: [String] = [],
                         wandParts: [WandPart] = [],
                         perks: [PerkType] = [],
                         inputs: [SandboxInput] = [],
                         camera: SandboxCamera = SandboxCamera(center: CellPosition(x: 16, y: 16), longEdgeCells: 32))
        -> SandboxScenario {
        SandboxScenario(id: id, title: title, summary: summary,
                        durationTicks: durationTicks, durationRationale: durationRationale,
                        worldWidth: worldWidth, worldHeight: worldHeight, seed: 1,
                        layout: SandboxLayout(shapes: shapes, player: player, creatures: creatures, spells: spells,
                                              wandParts: wandParts, perks: perks),
                        inputs: inputs, camera: camera)
    }

    /// Package root, derived from this file's path (Tests/SandboxScenariosTests/<file>).
    static var packageRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }
}

final class SandboxValidationTests: XCTestCase {
    private func assertRejects(_ scenario: SandboxScenario, _ expected: SandboxError,
                               file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try scenario.validate(), file: file, line: line) { error in
            XCTAssertEqual(error as? SandboxError, expected, file: file, line: line)
        }
    }

    func testFixtureIsValid() throws {
        try SandboxFixture.scenario().validate()
    }

    // MARK: - Library boundary

    /// The scenario library imports only SimulationCore: no UI, Metal, audio,
    /// Foundation, or wall-clock API.
    func testLibraryImportsOnlySimulationCoreAndNoClock() throws {
        let directory = SandboxFixture.packageRoot.appendingPathComponent("Sources/SandboxScenarios")
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil))
        var files = 0
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            files += 1
            let source = try String(contentsOf: url, encoding: .utf8)
            for line in source.split(separator: "\n") {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("import ") || trimmed.hasPrefix("@testable import ") || trimmed.hasPrefix("@_exported import ") {
                    XCTAssertEqual(trimmed, "import SimulationCore", "\(url.lastPathComponent): \(trimmed)")
                }
            }
            for banned in ["Clock", "Date(", "DispatchTime", "mach_absolute_time", "clock_gettime", "ProcessInfo", "SystemRandomNumberGenerator", ".random("] {
                XCTAssertFalse(source.contains(banned), "\(url.lastPathComponent) mentions \(banned)")
            }
        }
        XCTAssertGreaterThanOrEqual(files, 8)
    }

    // MARK: - Boss arena

    private func bossScenario(originX: Int, originY: Int) -> SandboxScenario {
        SandboxScenario(id: "fixture", title: "Fixture", summary: "A small valid scenario.",
                        durationTicks: 10, durationRationale: "Ten ticks.",
                        worldWidth: 160, worldHeight: 64, seed: 1,
                        layout: SandboxLayout(shapes: [], player: CellPosition(x: 2, y: 10),
                                              boss: BossArena(originX: originX, originY: originY, mirrored: false)),
                        inputs: [], camera: SandboxCamera(center: CellPosition(x: 80, y: 32), longEdgeCells: 160))
    }

    /// A 160x64 world has its exit band on row 4, so the arena's origin is on row 1.
    func testBossArenaOnTheExitBandUpToTheRightEdgeIsValid() throws {
        for originX in [0, 160 - BossArena.width] {
            try bossScenario(originX: originX, originY: 1).validate()
        }
    }

    func testBossArenaOffTheExitBandRejected() {
        for originY in [0, 2] {
            assertRejects(bossScenario(originX: 12, originY: originY),
                          .invalidBossArena(originX: 12, originY: originY))
        }
    }

    func testBossArenaPastTheRightEdgeRejected() {
        let originX = 160 - BossArena.width + 1
        assertRejects(bossScenario(originX: originX, originY: 1), .invalidBossArena(originX: originX, originY: 1))
    }

    // MARK: - Time box

    func testDurationBoundsAcceptedAndRejectedWithoutClamping() throws {
        try SandboxFixture.scenario(durationTicks: 1).validate()
        try SandboxFixture.scenario(durationTicks: 18000).validate()
        for ticks in [0, -1, 18001, Int.min, Int.max] {
            assertRejects(SandboxFixture.scenario(durationTicks: ticks), .durationOutOfRange(ticks))
        }
    }

    /// `durationTicks` has no default and is a plain `Int`: a scenario cannot
    /// be declared without a time box.
    func testDurationIsAMandatoryNonOptionalField() {
        let scenario = SandboxFixture.scenario(durationTicks: 42)
        let field = Mirror(reflecting: scenario).children.first { $0.label == "durationTicks" }
        XCTAssertTrue(field.map { type(of: $0.value) == Int.self } ?? false)
    }

    func testRunnerRejectsInvalidDurationBeforeRunning() {
        XCTAssertThrowsError(try SandboxRunner(scenario: SandboxFixture.scenario(durationTicks: 18001))) { error in
            XCTAssertEqual(error as? SandboxError, .durationOutOfRange(18001))
        }
    }

    // MARK: - Text and ids

    func testDuplicateIdRejected() throws {
        let scenario = SandboxFixture.scenario(id: "same-id")
        XCTAssertThrowsError(try SandboxCatalog.validate([scenario, SandboxFixture.scenario(id: "other"), scenario])) { error in
            XCTAssertEqual(error as? SandboxError, .duplicateId("same-id"))
        }
        try SandboxCatalog.validate([scenario, SandboxFixture.scenario(id: "other")])
    }

    func testMalformedIdRejected() throws {
        for id in ["", "Upper", "under_score", "-lead", "trail-", "double--dash", "space id", "tab\tid", "é",
                   String(repeating: "a", count: 49)] {
            assertRejects(SandboxFixture.scenario(id: id), .invalidId(id))
        }
        for id in ["a", "lava-meets-water", "x2-3y", String(repeating: "a", count: 48)] {
            try SandboxFixture.scenario(id: id).validate()
        }
    }

    func testEmptyRationaleRejected() {
        assertRejects(SandboxFixture.scenario(durationRationale: ""), .emptyText(.durationRationale))
        assertRejects(SandboxFixture.scenario(durationRationale: "   "), .emptyText(.durationRationale))
    }

    func testEmptyTitleAndSummaryRejected() {
        assertRejects(SandboxFixture.scenario(title: " "), .emptyText(.title))
        assertRejects(SandboxFixture.scenario(summary: ""), .emptyText(.summary))
    }

    func testMultiLineTextRejected() {
        assertRejects(SandboxFixture.scenario(title: "a\tb"), .textNotSingleLine(.title))
        assertRejects(SandboxFixture.scenario(summary: "a\r\nb"), .textNotSingleLine(.summary))
        assertRejects(SandboxFixture.scenario(durationRationale: "a\nb"), .textNotSingleLine(.durationRationale))
    }

    func testTitleLongerThanCaptionRejected() throws {
        try SandboxFixture.scenario(title: String(repeating: "t", count: 48)).validate()
        assertRejects(SandboxFixture.scenario(title: String(repeating: "t", count: 49)), .titleTooLong(49))
    }

    // MARK: - World and layout

    func testWorldSizeOutsideRangeRejected() {
        assertRejects(SandboxFixture.scenario(worldWidth: 15), .worldSizeOutOfRange(width: 15, height: 32))
        assertRejects(SandboxFixture.scenario(worldHeight: 513), .worldSizeOutOfRange(width: 32, height: 513))
    }

    func testShapeOutsideWorldRejected() {
        let inside = SandboxShape(.sand, SandboxRect(x: 0, y: 0, width: 32, height: 32))
        for rect in [SandboxRect(x: -1, y: 0, width: 2, height: 2), SandboxRect(x: 31, y: 0, width: 2, height: 2),
                     SandboxRect(x: 0, y: 31, width: 1, height: 2), SandboxRect(x: 0, y: 0, width: 0, height: 2),
                     SandboxRect(x: 0, y: 0, width: 2, height: -1), SandboxRect(x: Int.max, y: Int.max, width: Int.max, height: Int.max),
                     SandboxRect(x: 1, y: 1, width: Int.max, height: 1)] {
            assertRejects(SandboxFixture.scenario(shapes: [inside, SandboxShape(.sand, rect)]), .shapeOutsideWorld(index: 1))
        }
    }

    func testPlayerBodyOutsideWorldRejected() {
        for position in [CellPosition(x: -1, y: 6), CellPosition(x: 28, y: 6), CellPosition(x: 10, y: 24), CellPosition(x: Int.min, y: 0)] {
            assertRejects(SandboxFixture.scenario(player: position), .playerOutsideWorld(position))
        }
    }

    func testOutOfWorldCreatureRejected() throws {
        let scuttler = species(for: .scuttler)
        let valid = SandboxCreature(kind: .scuttler, position: CellPosition(x: 2, y: 6), direction: 1)
        // Origin outside the world.
        let outside = CellPosition(x: -1, y: 6)
        assertRejects(SandboxFixture.scenario(creatures: [valid, SandboxCreature(kind: .scuttler, position: outside, direction: 1)]),
                      .creatureOutsideWorld(index: 1, position: outside))
        // Origin inside, body crossing the right edge.
        let crossing = CellPosition(x: 32 - scuttler.width + 1, y: 6)
        assertRejects(SandboxFixture.scenario(creatures: [SandboxCreature(kind: .scuttler, position: crossing, direction: 1)]),
                      .creatureOutsideWorld(index: 0, position: crossing))
        // Body crossing the top edge.
        let crossingTop = CellPosition(x: 2, y: 32 - scuttler.height + 1)
        assertRejects(SandboxFixture.scenario(creatures: [SandboxCreature(kind: .scuttler, position: crossingTop, direction: 1)]),
                      .creatureOutsideWorld(index: 0, position: crossingTop))
        let flush = CellPosition(x: 32 - scuttler.width, y: 32 - scuttler.height)
        try SandboxFixture.scenario(creatures: [SandboxCreature(kind: .scuttler, position: flush, direction: -1)]).validate()
    }

    func testInvalidCreatureDirectionRejected() {
        assertRejects(SandboxFixture.scenario(creatures: [SandboxCreature(kind: .crawler, position: CellPosition(x: 2, y: 6), direction: 0)]),
                      .invalidDirection(0))
    }

    func testSpellLoadoutValidated() throws {
        try SandboxFixture.scenario(spells: Array(repeating: "firebolt", count: 8)).validate()
        assertRejects(SandboxFixture.scenario(spells: Array(repeating: "firebolt", count: 9)), .tooManySpells(9))
        assertRejects(SandboxFixture.scenario(spells: ["firebolt", "no-such-spell"]), .spellNotCastable("no-such-spell"))
        let uncastable = RecipeRegistry.blueprintById.values.filter { $0.lifetimeTicks == 0 }.map(\.id).sorted()
        for id in uncastable {
            assertRejects(SandboxFixture.scenario(spells: [id]), .spellNotCastable(id))
        }
    }

    func testRepeatedLayoutPerkRejected() throws {
        try SandboxFixture.scenario(perks: PerkType.allCases).validate()
        assertRejects(SandboxFixture.scenario(perks: [.glassCannon, .meleeImmunity, .glassCannon]),
                      .duplicatePerk(.glassCannon))
    }

    func testModifiersNeedACastableSpell() throws {
        try SandboxFixture.scenario(spells: ["trigger", "firebolt"]).validate()
        assertRejects(SandboxFixture.scenario(spells: ["trigger"]), .spellNotCastable("trigger"))
        assertRejects(SandboxFixture.scenario(spells: ["trigger", "timer"]), .spellNotCastable("trigger"))
        assertRejects(SandboxFixture.scenario(
            spells: ["trigger", "firebolt"],
            inputs: [SandboxInput(tick: 1, action: .cast(spell: "trigger", aim: CellPosition(x: 20, y: 20)))]),
                      .spellNotCastable("trigger"))
        let outside = SandboxInput(tick: 1, action: .castWand(aim: CellPosition(x: 32, y: 5)))
        assertRejects(SandboxFixture.scenario(spells: ["firebolt"], inputs: [outside]), .aimOutsideWorld(tick: 1))
        try SandboxFixture.scenario(spells: ["firebolt"],
                                    inputs: [SandboxInput(tick: 1, action: .castWand(aim: CellPosition(x: 31, y: 5)))]).validate()
    }

    func testWandPartsMustBeACoreGripAndEmitterThatAssemble() throws {
        func part(_ type: WandPartType, capacityDelta: Int8 = 0) -> WandPart {
            WandPart(partType: type, tier: 0, statDeltas: WandStatDeltas(capacityDelta: capacityDelta),
                     flags: [], partId: "fixture-\(type)")
        }
        let spells = ["firebolt", "waterjet"]
        let core = part(.core, capacityDelta: 1)
        let grip = part(.grip)
        let emitter = part(.emitter)
        try SandboxFixture.scenario(spells: spells, wandParts: [core, grip, emitter]).validate()

        // Wrong count, then wrong order.
        for parts in [[core], [core, grip], [core, grip, emitter, emitter], [grip, core, emitter]] {
            assertRejects(SandboxFixture.scenario(spells: spells, wandParts: parts), .invalidWandParts)
        }
        // A core adding no slot leaves capacity 1, which the plan refuses for two spells.
        let refused = SandboxFixture.scenario(spells: spells, wandParts: [part(.core), grip, emitter])
        assertRejects(refused, .invalidWandParts)
        XCTAssertThrowsError(try SandboxRunner(scenario: refused)) { error in
            XCTAssertEqual(error as? SandboxError, .invalidWandParts)
        }
    }

    // MARK: - Inputs

    func testInputAtOrBeyondTimeBoxRejected() throws {
        for tick in [10, 11, -1, Int.max, Int.min] {
            assertRejects(SandboxFixture.scenario(durationTicks: 10, inputs: [SandboxInput(tick: tick, action: .jump)]),
                          .inputOutsideTimeBox(tick: tick, durationTicks: 10))
        }
        try SandboxFixture.scenario(durationTicks: 10, inputs: [SandboxInput(tick: 0, action: .jump),
                                                                SandboxInput(tick: 9, action: .jump)]).validate()
    }

    func testOutOfWorldPaintRejected() {
        for rect in [SandboxRect(x: 30, y: 30, width: 3, height: 1), SandboxRect(x: -1, y: 10, width: 1, height: 1),
                     SandboxRect(x: 5, y: 5, width: 0, height: 1), SandboxRect(x: 5, y: 5, width: Int.max, height: Int.max)] {
            assertRejects(SandboxFixture.scenario(inputs: [SandboxInput(tick: 3, action: .paint(.water, rect))]),
                          .paintOutsideWorld(tick: 3))
        }
    }

    func testPaintBudgetPerTickRejected() throws {
        let rect = SandboxRect(x: 1, y: 10, width: 10, height: 10)
        try SandboxFixture.scenario(inputs: [SandboxInput(tick: 2, action: .paint(.water, rect))]).validate()
        let overBudget = [SandboxInput(tick: 2, action: .paint(.water, rect)),
                          SandboxInput(tick: 2, action: .paint(.sand, SandboxRect(x: 12, y: 10, width: 7, height: 7)))]
        assertRejects(SandboxFixture.scenario(inputs: overBudget), .paintBudgetExceeded(tick: 2, cells: 149))
    }

    func testCastValidated() {
        let aim = CellPosition(x: 30, y: 30)
        assertRejects(SandboxFixture.scenario(inputs: [SandboxInput(tick: 1, action: .cast(spell: "firebolt", aim: aim))]),
                      .castSpellNotInLoadout(tick: 1, spell: "firebolt"))
        assertRejects(SandboxFixture.scenario(spells: ["firebolt"],
                                              inputs: [SandboxInput(tick: 1, action: .cast(spell: "firebolt", aim: CellPosition(x: 32, y: 3)))]),
                      .aimOutsideWorld(tick: 1))
    }

    func testMoveOutsideUnitRangeRejected() {
        assertRejects(SandboxFixture.scenario(inputs: [SandboxInput(tick: 1, action: .move(2))]), .invalidMove(tick: 1, value: 2))
    }

    func testCameraValidated() throws {
        try SandboxFixture.scenario(camera: SandboxCamera(center: CellPosition(x: 0, y: 31), longEdgeCells: StreamedRun.viewEdgeCells)).validate()
        for camera in [SandboxCamera(center: CellPosition(x: 32, y: 0), longEdgeCells: 32),
                       SandboxCamera(center: CellPosition(x: 0, y: -1), longEdgeCells: 32),
                       SandboxCamera(center: CellPosition(x: 5, y: 5), longEdgeCells: 15),
                       SandboxCamera(center: CellPosition(x: 5, y: 5), longEdgeCells: StreamedRun.viewEdgeCells + 1)] {
            assertRejects(SandboxFixture.scenario(camera: camera), .invalidCamera)
        }
    }

    /// Validation reports the first failing field in declaration order.
    func testFirstFailureInFieldOrderWins() {
        assertRejects(SandboxFixture.scenario(id: "Bad", title: "", durationTicks: 0), .invalidId("Bad"))
        assertRejects(SandboxFixture.scenario(durationTicks: 0, durationRationale: ""), .durationOutOfRange(0))
    }

    func testRepeatingInputs() {
        XCTAssertEqual(SandboxInput.repeating(.jump, from: 2, through: 10, every: 4).map(\.tick), [2, 6, 10])
        XCTAssertEqual(SandboxInput.repeating(.jump, from: 2, through: 9, every: 4).map(\.tick), [2, 6])
    }

    // MARK: - Catalog

    func testCatalogValidatesAndEveryScenarioStatesARationale() throws {
        try SandboxCatalog.validate()
        XCTAssertGreaterThanOrEqual(SandboxCatalog.all.count, 3)
        for scenario in SandboxCatalog.all {
            XCTAssertFalse(scenario.durationRationale.allSatisfy(\.isWhitespace), scenario.id)
            XCTAssertNotNil(SandboxCatalog.scenario(id: scenario.id))
        }
        XCTAssertNil(SandboxCatalog.scenario(id: "no-such-scenario"))
    }

    /// The showcase script maps changed files to scenarios through
    /// `sourceFile`: each catalog scenario must name its own existing file in
    /// `Sources/SandboxScenarios/Scenarios/`, and each file there must be used.
    func testEveryCatalogScenarioHasADetectableSourceFile() throws {
        let scenariosDirectory = SandboxFixture.packageRoot.appendingPathComponent("Sources/SandboxScenarios/Scenarios")
        let files = try FileManager.default.contentsOfDirectory(atPath: scenariosDirectory.path)
            .filter { $0.hasSuffix(".swift") }.sorted()
        var referenced: [String] = []
        for scenario in SandboxCatalog.all {
            XCTAssertTrue(scenario.sourceFile.hasPrefix("SandboxScenarios/"), "\(scenario.id): \(scenario.sourceFile)")
            let basename = String(scenario.sourceFile.split(separator: "/").last ?? "")
            XCTAssertTrue(files.contains(basename), "\(scenario.id): no Scenarios/\(basename)")
            referenced.append(basename)
        }
        XCTAssertEqual(Set(referenced).count, referenced.count, "two scenarios share one source file")
        XCTAssertEqual(referenced.sorted(), files, "every file in Scenarios/ declares exactly one catalog scenario")
    }
}
