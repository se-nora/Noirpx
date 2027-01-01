@testable import SimulationCore
import WorldTestSupport
import XCTest

/// Exit routes under the real movement rules on the day's played worlds. This checks the
/// generated terrain of five worlds; it is no guarantee that every world has a route.
final class CaveExitRouteTests: XCTestCase {
    private static func level(forSeed seed: UInt64) -> Int {
        1 + Int(seed % UInt64(CaveRun.bossLevel))
    }

    func testTheDailySeedCanChooseEveryLevel() {
        let levels = (0..<UInt64(CaveRun.bossLevel)).map(Self.level(forSeed:))
        XCTAssertEqual(levels, Array(1...CaveRun.bossLevel))
    }

    func testFivePlayedWorldsHaveAnExitRoute() throws {
        try skipUnlessSlowTier()
        let width = 1024, height = 512
        print("EXIT ROUTE starting seed \(DailyWorld.seed)")
        var checked = 0
        for seed in DailyWorld.seeds {
            let level = Self.level(forSeed: seed)
            let world = ExitRouteWorld(world: ExitRouteWorld.playedWorld(base: seed, level: level,
                                                                         width: width, height: height))
            var route: [CharacterInput]?
            if case .route(let inputs) = try ExitRouteProbe().probe(world).verdict { route = inputs }
            print("EXIT ROUTE \(width)x\(height) level \(level) seed \(seed): \(route == nil ? "no" : "yes")")
            checked += 1
            guard let route else {
                XCTFail("No exit route: level \(level), seed \(seed)")
                continue
            }
            XCTAssertTrue(try world.replayReachesBand(route), "Route fails its replay: level \(level), seed \(seed)")
        }
        XCTAssertEqual(checked, 5)
    }
}
