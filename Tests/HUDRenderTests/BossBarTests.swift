@testable import GamePresentation
@testable import HUDRender
@testable import SimulationCore
import WorldTestSupport
import XCTest

final class BossBarTests: XCTestCase {
    private func boss(_ status: BossEncounter.Status, health: Int = 180) -> BossEncounter {
        let arena = BossArena(originX: 200, originY: 40, mirrored: false)
        return BossEncounter(arena: arena, status: status, health: health, position: arena.bossHome,
                             stage: .recover, stageTicksRemaining: 1, patternIndex: 0, target: nil,
                             hitFlashTicksRemaining: 0, addIds: [], rewardPickupIds: [])
    }

    private var visit: SanctuaryState {
        .inSanctuary(SanctuaryVisit(level: 8, shopInventory: SanctuaryShopInventory(offers: [], generationSeed: 1),
                                    enteredAtTick: 0,
                                    perkChoice: SanctuaryPerkChoice.generate(seed: 1, level: 8, activePerks: []),
                                    rerollIndex: 0))
    }

    // MARK: - H1: presence

    func testEngagedBossInARunningRunHasABar() {
        for sanctuary in [SanctuaryState.notInSanctuary, nil] {
            XCTAssertEqual(BossBarState(boss: boss(.engaged), outcome: .playing, sanctuaryState: sanctuary),
                           BossBarState(name: "Facet Regent", health: 180, maxHealth: 240))
        }
    }

    func testEveryOtherStateHasNoBar() {
        XCTAssertNil(BossBarState(boss: nil, outcome: .playing, sanctuaryState: .notInSanctuary))
        for status in BossEncounter.Status.allCases where status != .engaged {
            XCTAssertNil(BossBarState(boss: boss(status), outcome: .playing, sanctuaryState: .notInSanctuary),
                         "\(status)")
        }
        for outcome in [DisplayOutcome.died, nil] {
            XCTAssertNil(BossBarState(boss: boss(.engaged), outcome: outcome, sanctuaryState: .notInSanctuary),
                         "\(String(describing: outcome))")
        }
        XCTAssertNil(BossBarState(boss: boss(.engaged), outcome: .playing, sanctuaryState: visit))
    }

    func testTheHUDShowsNameAndHealthOnlyWithABar() throws {
        let canvas = try UICatalog.canvas().canvas
        func texts(_ scene: HUDRender.RunScene) throws -> [String] {
            var ui = GameUI.standard(canvas: canvas)
            return ui.displayList(state: try HUDRender.buildState(scene, canvas: canvas)).items.compactMap { item in
                guard case .text(_, let runs, _) = item else { return nil }
                return runs.map(\.text).joined()
            }
        }
        var scene = HUDRender.RunScene()
        let without = try texts(scene)
        XCTAssertFalse(without.contains("Facet Regent"), "\(without)")
        XCTAssertFalse(without.contains("180/240"), "\(without)")

        scene.bossBar = BossBarState(name: "Facet Regent", health: 180, maxHealth: 240)
        let with = try texts(scene)
        XCTAssertTrue(with.contains("Facet Regent"), "\(with)")
        XCTAssertTrue(with.contains("180/240"), "\(with)")

        scene.slotPicker = .save
        XCTAssertFalse(try texts(scene).contains("Facet Regent"), "a menu screen owns the canvas")
    }

    // MARK: - H2: placement

    /// The boss bar's frame, checked against every other frame of the HUD tree.
    private func frameClearOfTheHUD(_ state: DisplayListState, canvas: HUDCanvas, _ name: String) -> DisplayRect {
        var list = DisplayList(width: canvas.width, height: canvas.height)
        var bossRect = DisplayRect(x: 0, y: 0, width: 0, height: 0)
        var others: [(String, DisplayRect)] = []
        for child in GameUI.standard(canvas: canvas).children {
            var component = child
            let start = list.items.count
            component.renderScaled(into: &list, state: state, provider: .standard)
            let frame = component.frame
            let rect = DisplayRect(x: frame.origin.x, y: frame.origin.y,
                                   width: frame.size.width, height: frame.size.height)
            if component.id == "bossBar" {
                bossRect = rect
            } else if component.id == "touchControls" {
                // Its frame spans the four corners; the buttons are what it covers.
                for case .hitRegion(let button, _) in list.items[start...] { others.append((component.id, button)) }
            } else if rect.width > 0, rect.height > 0 {
                others.append((component.id, rect))
            }
        }
        XCTAssertTrue(others.contains { $0.0 == "hudBar" }, "\(name): \(others)")
        XCTAssertTrue(others.contains { $0.0 == "wandSlotStrip" }, "\(name): \(others)")
        XCTAssertGreaterThan(bossRect.width, 0, name)
        XCTAssertGreaterThanOrEqual(bossRect.x, state.safeAreaInsets.left, name)
        XCTAssertLessThanOrEqual(bossRect.x + bossRect.width, canvas.width - state.safeAreaInsets.right, name)
        XCTAssertGreaterThanOrEqual(bossRect.y, state.safeAreaInsets.top, name)
        for (id, other) in others {
            let intersects = bossRect.x < other.x + other.width && other.x < bossRect.x + bossRect.width
                && bossRect.y < other.y + other.height && other.y < bossRect.y + bossRect.height
            XCTAssertFalse(intersects, "\(name): boss bar \(bossRect) overlaps \(id) \(other)")
        }
        return bossRect
    }

    func testCatalogBarsStandInTheTopGapClearOfTheHUD() throws {
        for name in ["boss-bar", "boss-bar-phone"] {
            let entry = try XCTUnwrap(UICatalog.entries().first { $0.name == name }, name)
            guard case .hud(let state) = entry.content else { return XCTFail("\(name) is not a HUD entry") }
            let canvas = try entry.canvas ?? UICatalog.canvas().canvas
            let rect = frameClearOfTheHUD(state, canvas: canvas, name)
            XCTAssertEqual(rect.width, 200, name)
            XCTAssertEqual(rect.y, state.safeAreaInsets.top + 8, name)
        }
    }

    func testPortraitBarShrinksToTheGapOrDropsBelowTheStrip() throws {
        func bar(width: Int, height: Int) throws -> (state: DisplayListState, rect: DisplayRect) {
            let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: width, destinationHeight: height))
            XCTAssertEqual(canvas.width, width)
            var scene = HUDRender.RunScene()
            scene.bossBar = BossBarState(name: "Facet Regent", health: 180, maxHealth: 240)
            scene.touchControls = true
            scene.minimumTouchTarget = 44
            scene.safeAreaInsets = HUDInsets(top: 59, bottom: 34)
            let state = try HUDRender.buildState(scene, canvas: canvas)
            return (state, frameClearOfTheHUD(state, canvas: canvas, "\(width)x\(height)"))
        }
        let phone = try bar(width: 393, height: 852)
        XCTAssertGreaterThanOrEqual(phone.rect.width, 140)
        XCTAssertLessThan(phone.rect.width, 200)
        XCTAssertEqual(phone.rect.y, 59 + 8)

        let narrow = try bar(width: 320, height: 568)
        XCTAssertEqual(narrow.rect.width, 200)
        XCTAssertEqual(narrow.rect.x, 60)
        XCTAssertEqual(narrow.rect.y, WandSlotStrip.bottomEdge(state: narrow.state, provider: .standard) + 8)
    }

    func testNarrowFallbackClearsStatusesFlaskAndExitReadout() throws {
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: 320, destinationHeight: 568))
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        for status in CreatureStatus.allCases {
            run.applyPlayerStatus(StatusEffect(status: status, remainingTicks: 600, source: .spell, potency: 1))
        }
        run.flask.contents = [.water: 4, .acid: 4, .lava: 4, .blood: 4]
        var scene = HUDRender.RunScene()
        scene.bossBar = BossBarState(name: "Facet Regent", health: 180, maxHealth: 240)
        scene.touchControls = true
        scene.minimumTouchTarget = 44
        scene.safeAreaInsets = HUDInsets(top: 59, bottom: 34)
        scene.showExitReadout = true
        let state = try HUDRender.buildState(from: run, scene: scene, canvas: canvas)
        XCTAssertEqual(state.flaskContents.count, 4)
        XCTAssertNotNil(state.cellsToExit)
        XCTAssertGreaterThan(HudBar.statusBlockHeight(state: state, provider: .standard), 0, "no statuses applied")
        let rect = frameClearOfTheHUD(state, canvas: canvas, "320x568 full cluster")
        XCTAssertEqual(rect.y, WandSlotStrip.bottomEdge(state: state, provider: .standard) + 8)
    }
}
