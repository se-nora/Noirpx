@testable import SimulationCore
import WorldTestSupport
import XCTest

/// The way out of the spawn shaft: the template ends its shaft at any opening two
/// rows tall, so the generator carves on until the body can leave it.
final class CaveShaftExitTests: XCTestCase {
    /// On the daily worlds the finished cave has an open way out of the shaft, unless
    /// nothing that may be carved leads there.
    func testShaftExitLetsBodyLeave() {
        for seed in DailyWorld.seeds {
            for (width, height) in [(256, 128), (1024, 512)] {
                let label = "seed \(seed) \(width)×\(height)"
                let (world, exit) = CaveWorldGenerator(seed: seed, width: width, height: height).generateExitInspected()
                var carved = Set<Int>()
                if case .carved(let cells, _) = exit.first { carved.formUnion(cells) }
                switch exit.last {
                case .alreadyOpen(let route):
                    XCTAssertTrue(exit.route.isSuperset(of: route), label)
                case .carved(let cells, let route):
                    carved.formUnion(cells)
                    XCTAssertTrue(exit.route.isSuperset(of: route), label)
                case .noRoute:
                    continue
                case .spawnBlocked, nil:
                    XCTFail("\(label): \(String(describing: exit.last))")
                    continue
                }
                XCTAssertEqual(exit.cells, carved, label)
                assertEmpty(exit.route, in: world, label)
                XCTAssertTrue(bodyReachesExitBand(world, bodyWidth: FixtureCharacter.width, bodyHeight: FixtureCharacter.height), label)
            }
        }
    }

    /// Every cell of a way out is open in the finished world.
    private func assertEmpty(_ route: Set<Int>, in world: CaveWorld, _ label: String,
                             file: StaticString = #filePath, line: UInt = #line) {
        let (width, height) = (world.size.width, world.size.height)
        XCTAssertFalse(route.isEmpty, label, file: file, line: line)
        let filled = route.filter {
            world.material(at: CellPosition(x: $0 % width - width / 2, y: $0 / width - height / 2)) != .empty
        }
        XCTAssertEqual(filled.sorted(), [], "\(label): filled cells on the way out", file: file, line: line)
    }

    // MARK: - Hand-made grids

    private static let width = 160
    private static let height = 64
    private static let spawn = (12, 20)
    private let connector = CaveBodyConnector(generator: CaveWorldGenerator(seed: 1, width: width, height: height))

    /// Rock with a small room round the spawn and a large one to its right.
    private func twoRooms() -> [[Material]] {
        var grid = [[Material]](repeating: [Material](repeating: .solid, count: Self.width), count: Self.height)
        fill(&grid, columns: 10...20, rows: 20...38, with: .empty)
        fill(&grid, columns: 110...150, rows: 20...50, with: .empty)
        return grid
    }

    private func fill(_ grid: inout [[Material]], columns: ClosedRange<Int>, rows: ClosedRange<Int>, with material: Material) {
        for row in rows {
            for column in columns { grid[row][column] = material }
        }
    }

    private func cells(columns: ClosedRange<Int>, rows: ClosedRange<Int>) -> Set<Int> {
        Set(rows.flatMap { row in columns.map { row * Self.width + $0 } })
    }

    /// Whether the body gets from the spawn into the large room.
    private func leadsToTheLargeRoom(_ grid: [[Material]]) -> Bool {
        leads(grid, toColumn: 120, row: 20)
    }

    private func leads(_ grid: [[Material]], toColumn column: Int, row: Int) -> Bool {
        let room = BodyRoom(width: Self.width, height: Self.height, open: grid.flatMap { $0.map { $0 == .empty } })
        let reached = room.reach(from: Self.spawn.1 * Self.width + Self.spawn.0,
                                 through: room.fits(bodyWidth: FixtureCharacter.width, bodyHeight: FixtureCharacter.height))
        return reached[row * Self.width + column]
    }

    func testShaftExitJoinsTwoRoomsByTheShortestCarve() {
        var grid = twoRooms()
        XCTAssertFalse(leadsToTheLargeRoom(grid))
        let exit = connector.openShaftExit(grid: &grid, spawn: Self.spawn, keepOut: [])
        XCTAssertTrue(leadsToTheLargeRoom(grid))
        // Straight across: 89 columns of rock, one body tall.
        guard case .carved(let carved, let route) = exit else { return XCTFail("\(exit)") }
        XCTAssertEqual(carved.count, 89 * FixtureCharacter.height)
        // The route is the whole sweep: from the spawn's own box into the large room.
        XCTAssertTrue(carved.isSubset(of: route))
        XCTAssertTrue(route.isSuperset(of: cells(columns: 12...18, rows: 20...35)))
        XCTAssertTrue(route.contains { $0 % Self.width >= 110 })
        let carvedGrid = grid
        guard case .alreadyOpen = connector.openShaftExit(grid: &grid, spawn: Self.spawn, keepOut: []) else {
            return XCTFail("the carved way is not open")
        }
        XCTAssertEqual(grid, carvedGrid)
    }

    /// A wall that a later pass leaves across an open way is carved through again.
    func testShaftExitReopensAWayThatWasClosed() {
        var grid = twoRooms()
        fill(&grid, columns: 21...109, rows: 20...35, with: .empty)
        guard case .alreadyOpen = connector.openShaftExit(grid: &grid, spawn: Self.spawn, keepOut: []) else {
            return XCTFail("the way is not open")
        }
        fill(&grid, columns: 60...61, rows: 20...35, with: .solid)
        guard case .carved(let cells, _) = connector.openShaftExit(grid: &grid, spawn: Self.spawn, keepOut: []) else {
            return XCTFail("the wall was not carved")
        }
        XCTAssertEqual(cells, self.cells(columns: 60...61, rows: 20...35))
        XCTAssertTrue(leadsToTheLargeRoom(grid))
    }

    /// Of two equally large parts the one with the lowest cell is the cave: a spawn
    /// room that is that part is open, one that is the other gets a carve.
    func testShaftExitTakesTheLowestOfEquallyLargeParts() {
        for (otherRows, isOpen) in [(21...39, true), (19...37, false)] {
            var grid = twoRooms()
            fill(&grid, columns: 110...150, rows: 20...50, with: .solid)
            fill(&grid, columns: 110...120, rows: otherRows, with: .empty)
            let exit = connector.openShaftExit(grid: &grid, spawn: Self.spawn, keepOut: [])
            switch exit {
            case .alreadyOpen: XCTAssertTrue(isOpen, "\(otherRows)")
            case .carved: XCTAssertFalse(isOpen, "\(otherRows)")
            case .noRoute, .spawnBlocked: XCTFail("\(otherRows): \(exit)")
            }
        }
    }

    func testShaftExitLeavesTheGridWhenAVaultIsAllRound() {
        let original = twoRooms()
        var grid = original
        let vault = cells(columns: 8...22, rows: 18...40).subtracting(cells(columns: 10...20, rows: 20...38))
        XCTAssertEqual(connector.openShaftExit(grid: &grid, spawn: Self.spawn, keepOut: vault), .noRoute)
        XCTAssertEqual(grid, original)
    }

    func testShaftExitLeavesTheGridWhenTheSpawnIsBlocked() {
        var original = twoRooms()
        original[Self.spawn.1 + FixtureCharacter.height - 1][Self.spawn.0 + FixtureCharacter.width - 1] = .solid
        var grid = original
        XCTAssertEqual(connector.openShaftExit(grid: &grid, spawn: Self.spawn, keepOut: []), .spawnBlocked)
        XCTAssertEqual(grid, original)
    }

    /// A block as tall as an arena, down to the border: the carve goes over it.
    func testShaftExitGoesRoundKeptOutCells() {
        let original = twoRooms()
        var grid = original
        let block = cells(columns: 40...90, rows: 1...45)
        let exit = connector.openShaftExit(grid: &grid, spawn: Self.spawn, keepOut: block)
        XCTAssertTrue(leadsToTheLargeRoom(grid))
        guard case .carved(let carved, _) = exit else { return XCTFail("\(exit)") }
        XCTAssertTrue(carved.isDisjoint(with: block))
        let changed = Set((0..<(Self.width * Self.height)).filter {
            grid[$0 / Self.width][$0 % Self.width] != original[$0 / Self.width][$0 % Self.width]
        })
        XCTAssertEqual(changed, carved)
    }

    /// Lava over the open part of the way becomes rock; without the route among the
    /// kept cells the containment walls the passage under it instead.
    func testLavaContainmentKeepsTheShaftExitOpen() {
        var grid = twoRooms()
        fill(&grid, columns: 21...60, rows: 20...35, with: .empty)
        fill(&grid, columns: 40...42, rows: 36...37, with: .lava)
        guard case .carved(let carved, let route) = connector.openShaftExit(grid: &grid, spawn: Self.spawn, keepOut: []) else {
            return XCTFail("no carve")
        }
        XCTAssertTrue(leadsToTheLargeRoom(grid))
        var withoutRoute = grid
        connector.generator.containLava(grid: &withoutRoute, width: Self.width, height: Self.height, keepEmpty: carved)
        XCTAssertFalse(leadsToTheLargeRoom(withoutRoute))
        connector.generator.containLava(grid: &grid, width: Self.width, height: Self.height, keepEmpty: route)
        XCTAssertTrue(leadsToTheLargeRoom(grid))
        XCTAssertTrue(route.allSatisfy { grid[$0 / Self.width][$0 % Self.width] == .empty })
        XCTAssertEqual(grid[36][41], .solid)
    }

    /// The same for a way that needed no carve: the pool hangs over the passage from
    /// the spawn room to a large room that goes further down.
    func testLavaContainmentKeepsAnAlreadyOpenExitOpen() {
        var grid = twoRooms()
        fill(&grid, columns: 21...109, rows: 20...35, with: .empty)
        fill(&grid, columns: 110...150, rows: 5...19, with: .empty)
        fill(&grid, columns: 40...42, rows: 36...37, with: .lava)
        let original = grid
        guard case .alreadyOpen(let route) = connector.openShaftExit(grid: &grid, spawn: Self.spawn, keepOut: []) else {
            return XCTFail("the way is not open")
        }
        XCTAssertEqual(grid, original)
        XCTAssertTrue(route.isSuperset(of: cells(columns: 110...116, rows: 5...20)), "the route does not go all the way down")
        var withoutRoute = grid
        connector.generator.containLava(grid: &withoutRoute, width: Self.width, height: Self.height, keepEmpty: [])
        XCTAssertFalse(leads(withoutRoute, toColumn: 110, row: 5))
        connector.generator.containLava(grid: &grid, width: Self.width, height: Self.height, keepEmpty: route)
        XCTAssertTrue(leads(grid, toColumn: 110, row: 5))
        XCTAssertTrue(route.allSatisfy { grid[$0 / Self.width][$0 % Self.width] == .empty })
        XCTAssertEqual(grid[36][41], .solid)
    }

    /// The carve keeps a cell away from lava and never takes the floor of a pool.
    func testShaftExitKeepsOffDangerAndLiquids() {
        var grid = twoRooms()
        fill(&grid, columns: 60...64, rows: 24...27, with: .lava)
        fill(&grid, columns: 80...84, rows: 40...43, with: .water)
        let exit = connector.openShaftExit(grid: &grid, spawn: Self.spawn, keepOut: [])
        XCTAssertTrue(leadsToTheLargeRoom(grid))
        guard case .carved(let carved, _) = exit else { return XCTFail("\(exit)") }
        XCTAssertTrue(carved.isDisjoint(with: cells(columns: 59...65, rows: 23...28)))
        XCTAssertTrue(carved.isDisjoint(with: cells(columns: 80...84, rows: 39...43)))
    }
}
