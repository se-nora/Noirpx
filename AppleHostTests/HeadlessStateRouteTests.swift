#if os(macOS)
import GamePersistence
import GamePresentation
import SimulationCore
import XCTest
@testable import Noirpx

/// Drives every route in `scripts/headless-states/` on the windowless host, so
/// the menu paths agents follow to reach a game state cannot silently rot.
@MainActor
final class HeadlessStateRouteTests: XCTestCase {
    private struct Route {
        static let seedDigit = "click-tag titleSeedDigit:"

        let name: String
        let screen: AppScreen
        let streamedRun: String?
        let lines: [String]

        /// The seed the route types on the keypad, nil when it types none.
        var typedSeed: UInt64? {
            UInt64(lines.filter { $0.hasPrefix(Self.seedDigit) }.map { $0.dropFirst(Self.seedDigit.count) }.joined())
        }
    }

    /// Routes whose script or assertions depend on what their seed generates.
    /// Every other route that types a seed takes the day's.
    private static let fixedSeedRoutes: Set<String> = [
        // Buys offers 10, 7, 5 and 0 of seed 42's list of 11.
        "sanctuary-shop-bought",
        // Each needs a first fall that hurts and does not kill.
        "streamed-hurt", "streamed-corridor",
        // Needs a lethal first fall.
        "streamed-died",
        // Two blasts at a fixed pixel, then a recorded drop it survives.
        "streamed-map", "streamed-map-local",
        // Walks a recorded path to fixed depths.
        "streamed-sanctuary",
        // Assert full health, which not every world leaves.
        "streamed-run", "streamed-gallery", "explosion-brush",
    ]

    /// `lines` with the day's seed in place of the one they type.
    private static func typingDailySeed(_ lines: [String]) -> [String] {
        let digits = String(DailyWorld.seed).map { Route.seedDigit + String($0) }
        var typed: [String] = []
        for line in lines {
            if line.hasPrefix("boss-arena ") {
                typed.append("boss-arena \(DailyWorld.seed)")
            } else if !line.hasPrefix(Route.seedDigit) {
                typed.append(line)
            } else if typed.last?.hasPrefix(Route.seedDigit) != true {
                typed += digits
            }
        }
        return typed
    }

    private var saveRoot: URL?
    private var previousSaveDirectory: String?

    private func routes() throws -> [Route] {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("scripts/headless-states")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        return try files.sorted { $0.path < $1.path }.map { file in
            let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map(String.init)
            func header(_ key: String) -> String? {
                lines.first { $0.hasPrefix("# \(key): ") }.map { String($0.dropFirst(key.count + 4)) }
            }
            XCTAssertNotNil(header("shows"), "\(file.lastPathComponent) does not say what it shows")
            let screen = try XCTUnwrap(header("screen").flatMap(AppScreen.init(rawValue:)), file.lastPathComponent)
            let name = file.deletingPathExtension().lastPathComponent
            let commands = lines.filter { !HeadlessCommand.isIgnorable($0) }
            return Route(name: name, screen: screen,
                         streamedRun: header("args").map { String($0.dropFirst("--streamed-run ".count)) },
                         lines: Self.fixedSeedRoutes.contains(name) ? commands : Self.typingDailySeed(commands))
        }
    }

    /// Which run a failure happened in, so its seed can be replayed.
    private func runSummary(_ bundle: SnapshotBundle?, typedSeed: UInt64?) -> String {
        guard let bundle, bundle.renderFrame != nil else {
            return "no run loaded, route types \(typedSeed.map { "seed \($0)" } ?? "no seed")"
        }
        return "seed \(bundle.seed), health \(bundle.health), tick \(bundle.totalSteps)"
    }

    func testRunSummaryNamesTheSeedOrSaysNoRun() {
        for bundle in [SnapshotBundle.empty, nil] {
            XCTAssertEqual(runSummary(bundle, typedSeed: 7), "no run loaded, route types seed 7")
            XCTAssertEqual(runSummary(bundle, typedSeed: nil), "no run loaded, route types no seed")
        }
    }

    /// A route whose run draws its own seed can die in it at random.
    func testStreamedRoutesTypeTheirSeed() throws {
        for route in try routes() {
            XCTAssertFalse(route.lines.contains("click-tag titleStreamedRun"), "\(route.name) draws a seed")
            XCTAssertFalse(route.lines.contains("click-tag titleSeedRandom"), "\(route.name) draws a seed")
            if route.streamedRun != nil {
                XCTAssertNotNil(route.typedSeed, route.name)
            }
        }
    }

    override func setUp() async throws {
        try await super.setUp()
        previousSaveDirectory = ProcessInfo.processInfo.environment[SaveStore.directoryEnvironmentKey]
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("headless-routes-\(UUID().uuidString)", isDirectory: true)
        saveRoot = root
        SaveStore.setSharedForTesting(SaveStore(directory: root.appendingPathComponent("test-saves")))
    }

    override func tearDown() async throws {
        if let previousSaveDirectory {
            setenv(SaveStore.directoryEnvironmentKey, previousSaveDirectory, 1)
        } else {
            unsetenv(SaveStore.directoryEnvironmentKey)
        }
        SaveStore.setSharedForTesting(nil)
        if let root = saveRoot { try? FileManager.default.removeItem(at: root) }
        saveRoot = nil
        previousSaveDirectory = nil
        try await super.tearDown()
    }

    func testEveryAppScreenHasARoute() throws {
        XCTAssertEqual(Set(try routes().map(\.screen)), Set(AppScreen.allCases))
    }

    /// Route waits only guard against a hang, so they take the shared default.
    func testRoutesLeaveUntilOnTheSharedLimit() throws {
        for route in try routes() {
            XCTAssertFalse(route.lines.contains { $0.contains("timeout=") }, route.name)
        }
    }

    func testRouteGroupsStayBounded() throws {
        XCTAssertLessThanOrEqual(try routes().count, 10 * 4, "more than 4 routes per group: add route groups")
    }

    private func runRoute(_ route: Route) async {
        guard let root = saveRoot else {
            XCTFail("\(route.name): saveRoot not set")
            return
        }
        let directory = root.appendingPathComponent(route.name, isDirectory: true)
        var options = HeadlessOptions(outputDirectory: directory, mode: .serve(idleTimeoutSeconds: 60))
        // `click x y` and `move x y` count capture pixels, so such a route needs the scale `goto` runs at.
        let pointsAtPixels = route.lines.contains { $0.hasPrefix("click ") || $0.hasPrefix("move ") }
        options.scale = pointsAtPixels ? HeadlessOptions.defaultScale : 1
        options.streamedRun = route.streamedRun
        do {
            let trace = try HeadlessSession.claimTrace(in: directory)
            let host = try HeadlessHost(options: options)
            defer { host.shutdown() }
            let session = HeadlessSession(host: host, trace: trace)
            await host.step(frames: HeadlessHost.titleSettleFrames)
            var goldBeforeGrant = 0
            for line in route.lines {
                if line.hasPrefix("grant-gold") {
                    goldBeforeGrant = host.model.currentBundle?.runGold ?? 0
                }
                let reply = await session.execute(line)
                XCTAssertTrue(reply.ok, "\(route.name): \(line): \(reply.json); "
                              + runSummary(host.model.currentBundle, typedSeed: route.typedSeed))
                if !reply.ok { break }
                if line == "dig-to-exit" {
                    assertInSanctuaryUnhurt(reply.fields, host, route)
                }
            }
            let summary = "\(route.name): \(runSummary(host.model.currentBundle, typedSeed: route.typedSeed))"
            XCTAssertEqual(host.model.appScreen, route.screen, summary)
            let state = await session.execute("state").fields
            XCTAssertEqual(state["screen"] as? String, route.screen.rawValue, summary)
            let inRun = [AppScreen.playing, .paused, .died].contains(route.screen)
            XCTAssertEqual(state["position"] is [String: Any], inRun, "\(summary): position")
            let streamed = route.streamedRun != nil
            XCTAssertEqual(state["world"] as? String, inRun ? (streamed ? "streamed" : "cave") : nil, summary)
            if let bundle = host.model.currentBundle, bundle.renderFrame != nil, bundle.runWorldKind == .streamed {
                XCTAssertEqual(state["seed"] as? String, route.typedSeed.map(String.init), summary)
            }
            if ["explosion-brush", "streamed-run", "streamed-gallery"].contains(route.name) {
                let seed = try XCTUnwrap(route.typedSeed, route.name)
                XCTAssertEqual(state["seed"] as? String, String(seed), summary)
                XCTAssertEqual(state["health"] as? Int, CaveRun.baseMaxHealth, summary)
            }
            if route.name == "title" {
                XCTAssertTrue(session.clickableElements().map(\.tag).contains(.titleStreamedRun))
            }
            if route.name == "seed-entry" {
                let tags = session.clickableElements().map(\.tag)
                XCTAssertTrue(tags.contains(.titleSeedRandom))
                XCTAssertFalse(tags.contains(.titleDailyRun), "title buttons stay clickable under the seed keypad")
            }
            if route.name == "boss-arena" {
                try await assertBossArena(session, host)
            }
            if route.name == "brush-outline" {
                XCTAssertNotNil(host.model.displayState?.brushPointer, "the pointer rests on the world")
            }
            if route.name == "streamed-creature" {
                XCTAssertFalse(try XCTUnwrap(host.model.currentBundle).creatures.isEmpty, "the run has creatures")
            }
            if route.name == "streamed-hurt" {
                XCTAssertTrue((1...99).contains(try XCTUnwrap(state["health"] as? Int)), "hurt, alive: \(state)")
            }
            if route.name == "streamed-map" || route.name == "streamed-map-local" {
                XCTAssertGreaterThanOrEqual(try XCTUnwrap(state["health"] as? Int), 20, "blasts leave it alive: \(state)")
                XCTAssertTrue(host.model.showWorldMap, "\(route.name): the map is open")
                XCTAssertEqual(host.model.worldMapView, route.name == "streamed-map" ? .world : .local, route.name)
            }
            if route.name == "streamed-sanctuary" {
                XCTAssertGreaterThan(try XCTUnwrap(state["health"] as? Int), 0, "alive below the room: \(state)")
                XCTAssertEqual(host.model.currentBundle?.inStreamedSanctuary, false, "left through the undercroft")
            }
            if route.name == "streamed-died" {
                XCTAssertEqual(state["health"] as? Int, 0, route.name)
                XCTAssertEqual(host.model.currentBundle?.causeOfDeath, .fallDamage, route.name)
            }
            if route.name == "sanctuary" {
                // Its screen is `playing`, as for a run that never got there.
                XCTAssertTrue(session.clickableElements().map(\.tag).contains(.exitSanctuary))
                try await buyWithPanelKey(session, host)
            }
            if route.name == "sanctuary-perk-taken" {
                let bundle = try XCTUnwrap(host.model.currentBundle)
                guard case .inSanctuary(let visit) = bundle.sanctuaryState else {
                    return XCTFail("not in the sanctuary: \(state)")
                }
                let taken = try XCTUnwrap(visit.perkChoice.taken, "the choice is taken")
                XCTAssertFalse(visit.perkChoice.isOpen)
                XCTAssertTrue(bundle.activePerks.contains(taken), "the taken perk is active")
                XCTAssertFalse(bundle.activePerks.isEmpty)
            }
            if route.name == "sanctuary-shop-bought" {
                try assertShopBought(host, goldBeforeGrant: goldBeforeGrant, state: state)
            }
            if route.name == "sanctuary-shop-rerolled" {
                try assertShopRerolled(host, goldBeforeGrant: goldBeforeGrant, state: state)
            }
        } catch {
            XCTFail("\(route.name): \(error)")
        }
    }

    /// `dig-to-exit` blocks until the run is in the sanctuary, and the fall
    /// there takes no health.
    private func assertInSanctuaryUnhurt(_ reply: [String: Any], _ host: HeadlessHost, _ route: Route) {
        XCTAssertNotNil(reply["elapsedMs"] as? Int, route.name)
        guard case .inSanctuary = host.model.sanctuaryState else {
            return XCTFail("\(route.name): dig-to-exit returned outside the sanctuary: \(host.model.sanctuaryState)")
        }
        XCTAssertEqual(host.model.appScreen, .playing, route.name)
        XCTAssertEqual(host.model.currentBundle?.health, host.model.currentBundle?.maxHealth, route.name)
    }

    /// The boss level with the boss fighting and its bar shown; its exit is
    /// sealed, so `dig-to-exit` refuses at once.
    private func assertBossArena(_ session: HeadlessSession, _ host: HeadlessHost) async throws {
        let bundle = try XCTUnwrap(host.model.currentBundle)
        XCTAssertEqual(bundle.level, CaveRun.bossLevel)
        XCTAssertEqual(bundle.boss?.status, .engaged)
        XCTAssertNotNil(host.model.displayState?.bossBar, "the boss bar is shown")
        let refused = await session.execute("dig-to-exit")
        XCTAssertFalse(refused.ok)
        XCTAssertEqual(refused.status, 1, "a refusal, not a timeout")
        XCTAssertEqual(refused.fields["error"] as? String, "dig-to-exit: the exit is sealed by the boss")
    }

    private func runRouteGroup(_ groupIndex: Int) async throws {
        let allRoutes = try routes()
        let groupRoutes = allRoutes.enumerated().compactMap { index, route in
            index % 10 == groupIndex ? route : nil
        }
        for route in groupRoutes {
            await runRoute(route)
        }
    }

    func testRouteGroup0() async throws { try await runRouteGroup(0) }
    func testRouteGroup1() async throws { try await runRouteGroup(1) }
    func testRouteGroup2() async throws { try await runRouteGroup(2) }
    func testRouteGroup3() async throws { try await runRouteGroup(3) }
    func testRouteGroup4() async throws { try await runRouteGroup(4) }
    func testRouteGroup5() async throws { try await runRouteGroup(5) }
    func testRouteGroup6() async throws { try await runRouteGroup(6) }
    func testRouteGroup7() async throws { try await runRouteGroup(7) }
    func testRouteGroup8() async throws { try await runRouteGroup(8) }
    func testRouteGroup9() async throws { try await runRouteGroup(9) }

    /// The shop after the route bought indices 10, 7, 5 and 0 of the seed-42
    /// level-1 list: those four offers are gone, each kind took effect and the
    /// gold fell by exactly their prices.
    private func assertShopBought(_ host: HeadlessHost, goldBeforeGrant: Int, state: [String: Any]) throws {
        let bundle = try XCTUnwrap(host.model.currentBundle)
        guard case .inSanctuary(let visit) = bundle.sanctuaryState else {
            return XCTFail("not in the sanctuary: \(state)")
        }
        let full = SanctuaryShopGenerator.generate(
            seed: 42, level: visit.level - 1, unlockedSpellIds: RecipeRegistry.standard.recipes.map(\.id),
            activePerks: [], freeChoicePerks: visit.perkChoice.offers).offers
        let boughtIndices = [10, 7, 5, 0]
        let bought = boughtIndices.map { full[$0] }
        XCTAssertEqual(bought.map(\.item.kind), [.perk, .flaskFill, .wand, .spell])
        XCTAssertEqual(visit.shopInventory.offers.map(\.id),
                       full.indices.filter { !boughtIndices.contains($0) }.map { full[$0].id },
                       "the full list minus the four bought")
        XCTAssertEqual(bundle.runGold, goldBeforeGrant + 1000 - bought.map(\.price).reduce(0, +))

        guard case .perk(let perk) = bought[0].item, case .flaskFill(let fill) = bought[1].item,
              case .wand(let wand) = bought[2].item, case .spell(let spell) = bought[3].item else {
            return XCTFail("kinds: \(bought)")
        }
        XCTAssertEqual(bundle.activePerks.count, 2, "the free perk and the bought one")
        XCTAssertTrue(bundle.activePerks.contains(perk))
        XCTAssertEqual(bundle.flask.contents, [fill.material: min(fill.cells, bundle.flask.capacity)])
        var expectedSlots = wand.slots
        expectedSlots[wand.slotIndexForNewSpell] = spell
        XCTAssertEqual(bundle.activeWand.slots, expectedSlots, "the bought wand holds the bought spell")
    }

    /// The shop after the route rerolled it once: the price is paid, the visit
    /// is used and the offers are the day's seed's level-1 reroll of the first list.
    private func assertShopRerolled(_ host: HeadlessHost, goldBeforeGrant: Int, state: [String: Any]) throws {
        let bundle = try XCTUnwrap(host.model.currentBundle)
        guard case .inSanctuary(let visit) = bundle.sanctuaryState else {
            return XCTFail("not in the sanctuary: \(state)")
        }
        let unlockedSpellIds = RecipeRegistry.standard.recipes.map(\.id)
        let first = SanctuaryShopGenerator.generate(
            seed: DailyWorld.seed, level: visit.level - 1, unlockedSpellIds: unlockedSpellIds,
            activePerks: [], freeChoicePerks: visit.perkChoice.offers)
        let expected = SanctuaryShopGenerator.rerolled(
            first, seed: DailyWorld.seed, level: visit.level - 1, rerollIndex: 1, unlockedSpellIds: unlockedSpellIds,
            activePerks: bundle.activePerks, freeChoicePerks: visit.perkChoice.offers)
        XCTAssertEqual(bundle.runGold, goldBeforeGrant + 1000 - SanctuaryVisit.rerollPrice)
        XCTAssertEqual(visit.rerollIndex, 1)
        XCTAssertTrue(visit.isRerollUsed)
        XCTAssertEqual(visit.shopInventory.offers, expected.offers)
        XCTAssertNotEqual(visit.shopInventory.offers, first.offers, "the reroll changed the offers")
    }

    /// A panel key typed through the app's event dispatch buys once: neither
    /// its release nor a repeat buys the next offer.
    private func buyWithPanelKey(_ session: HeadlessSession, _ host: HeadlessHost) async throws {
        func run(_ line: String) async {
            let reply = await session.execute(line)
            XCTAssertTrue(reply.ok, "sanctuary: \(line): \(reply.json)")
        }
        func shop() throws -> (gold: Int, rows: [SanctuaryPanelRow]) {
            let bundle = try XCTUnwrap(host.model.currentBundle)
            guard case .inSanctuary(let visit) = bundle.sanctuaryState else {
                return try XCTUnwrap(nil as (Int, [SanctuaryPanelRow])?, "not in the sanctuary")
            }
            return (bundle.runGold, SanctuaryPanelComponent.rows(inventory: visit.shopInventory, gold: bundle.runGold))
        }

        await run("grant-gold 1000")
        await run("frames 30")
        let before = try shop()
        let price = try XCTUnwrap(before.rows.first).price
        await run("key g")
        await run("frames 30")
        let bought = try shop()
        XCTAssertEqual(bought.rows.count, before.rows.count - 1)
        XCTAssertEqual(bought.gold, before.gold - price)

        // A repeat that did buy would have an affordable offer to take.
        XCTAssertEqual(bought.rows.first?.affordable, true)
        host.keyDown(keyCode: 5, characters: "g", isARepeat: true)
        await run("frames 30")
        let repeated = try shop()
        XCTAssertEqual(repeated.rows.count, bought.rows.count)
        XCTAssertEqual(repeated.gold, bought.gold)
        host.keyUp(keyCode: 5, characters: "g")
    }
}
#endif
