import Synchronization
import WorldTestSupport
import XCTest
@testable import SimulationCore

/// How often ground chasers reach a still player in generated Cave Run terrain,
/// why they stall, and which hop height a walker would need.
///
/// The three slow tests measure one seed each, and all three must run: the last
/// to finish builds the tables of all, every line starting with `CHASE|`, and
/// writes them to the file named by `NOIRPX_CHASE_TABLE`. While a seed is still
/// missing, `<that file>.missing` names it. Without the variable no table is
/// built and no file written. `NOIRPX_WORLD_SEED` selects the case set: this value gives the tables recorded in the goal
/// `creature-chase-cave-measurement`, and without it the caves of the current
/// UTC day are measured:
/// `NOIRPX_WORLD_SEED=14505432815329699679 NOIRPX_SLOW_TESTS=1 NOIRPX_CHASE_TABLE="$PWD/.goal/chase.txt" python3 scripts/run-unit-tests.py --filter CreatureChaseCaveMeasurementTests -c release --scratch-path .build`
final class CreatureChaseCaveMeasurementTests: XCTestCase {
    private static let kinds: [Creature.Kind] = [.crawler, .basher, .scuttler]
    private static let levels = 1...3
    private static let seedCount = 3
    private static let heights = 1...4
    /// Foot-row differences between a creature and the player.
    private static let riseBuckets = [(name: "0-8", rows: 0...8), (name: "9-15", rows: 9...15),
                                      (name: "16+", rows: 16...512)]
    /// Pairs chased per seed, level, kind and rise bucket. The near bucket
    /// gets more: a walker seldom connects further pairs, and the measurement
    /// wants at least 30 solvable cases on the recorded seeds.
    private static let pairsPerBucket = [4, 1, 1]
    /// Columns between the player spots the scan visits.
    private static let spotStride = 16
    /// Chebyshev reach of the route searches from the player's center.
    private static let routeRadius = 128
    private static let tickLimit = 3600
    private static let settleTicks = 120
    /// Cells simulated around the player, as the app's camera window does.
    private static let activeHalfWidth = 150
    private static let activeHalfHeight = 94

    // MARK: - Fast

    /// The test's walker makes the same move as `advanceAlongPath` from every
    /// position of a terrain with steps, ledges, a gap, acid and a low ceiling.
    func testWalkerCopyMatchesAdvanceAlongPathAtHeightOne() {
        let rect = CellRect(minX: 0, minY: 0, maxX: 63, maxY: 31)
        let terrain = Terrain(rect: rect) { cell in
            let floorTop: Int
            switch cell.x {
            case 0..<12: floorTop = 4
            case 12..<20: floorTop = 5
            case 20..<28: floorTop = 7
            case 28..<32: floorTop = -1
            case 32..<40: floorTop = 6
            case 40..<44: floorTop = 5
            default: floorTop = 4
            }
            if cell.y <= floorTop { return cell.x >= 46 && cell.x < 50 && cell.y == floorTop ? .acid : .solid }
            if cell.x >= 52 && cell.x < 58 && cell.y >= 10 { return .solid }
            if cell.x >= 14 && cell.x < 17 && cell.y == 10 { return .solid }
            return .empty
        }
        var tally = Agreement()
        var walks = 0, hopsUp = 0, hopsDown = 0, refusals = 0
        for kind in Self.kinds {
            let walker = Walker(kind: kind, terrain: terrain)
            for y in 0...20 {
                for x in 0...58 {
                    let position = CellPosition(x: x, y: y)
                    guard walker.isSafe(position) else { continue }
                    for step in [-1, 1] {
                        for climbing in [false, true] {
                            let next = tally.compare(walker, from: position, step: step, climbing: climbing)
                            guard let next else { refusals += 1; continue }
                            if next.y > y { hopsUp += 1 } else if next.y < y { hopsDown += 1 } else { walks += 1 }
                        }
                    }
                }
            }
        }
        XCTAssertEqual(tally.disagreements, 0)
        XCTAssertGreaterThan(walks, 0)
        XCTAssertGreaterThan(hopsUp, 0)
        XCTAssertGreaterThan(hopsDown, 0)
        XCTAssertGreaterThan(refusals, 0)
    }

    /// A two-row step needs hop height 2, upwards as a hop and downwards as a
    /// drop, and a drop never passes through a thin ledge.
    func testRouteCountsHopAndDropSeparately() {
        let step = Terrain(rect: CellRect(minX: 0, minY: 0, maxX: 63, maxY: 31)) { cell in
            cell.y <= (cell.x < 32 ? 3 : 5) ? .solid : .empty
        }
        let walker = Walker(kind: .crawler, terrain: step)
        let low = CellPosition(x: 10, y: 4)
        let high = CellPosition(x: 50, y: 6)
        let playerHigh = CellPosition(x: 48, y: 6)
        let playerLow = CellPosition(x: 8, y: 4)
        XCTAssertNil(walker.route(from: low, up: 1, down: 1, toPlayerAt: playerHigh))
        XCTAssertNotNil(walker.route(from: low, up: 2, down: 0, toPlayerAt: playerHigh))
        XCTAssertNil(walker.route(from: high, up: 4, down: 1, toPlayerAt: playerLow))
        XCTAssertNotNil(walker.route(from: high, up: 0, down: 2, toPlayerAt: playerLow))

        let ledge = Terrain(rect: CellRect(minX: 0, minY: 0, maxX: 31, maxY: 31)) { cell in
            if cell.y <= 3 { return .solid }
            return cell.y == 7 && cell.x < 16 ? .solid : .empty
        }
        let above = Walker(kind: .crawler, terrain: ledge)
        XCTAssertNil(above.hopLanding(from: CellPosition(x: 2, y: 8), step: 1, rows: -4))
    }

    /// The attribution of a chase agrees with what the creature did: at a
    /// two-row step the pathed chaser stalls and every cause tick is named.
    func testChaseAttributesEveryFallbackTick() throws {
        var cells: [CellPosition: Material] = [:]
        for x in 0..<96 {
            for y in 0..<(x < 48 ? 4 : 6) { cells[CellPosition(x: x, y: y)] = .solid }
        }
        let player = CellPosition(x: 60, y: 6)
        let run = try CaveRun.authored(seed: 1, width: 96, height: 64, cells: cells, playerPosition: player)
        let chase = try Self.chase(run.detachedCopy(), kind: .crawler, creature: CellPosition(x: 36, y: 4),
                                   player: player, pathing: true, tickLimit: 600)
        XCTAssertNil(chase.reachedTick)
        XCTAssertEqual(chase.mismatches, 0)
        XCTAssertGreaterThan(chase.moveTicks, 0)
        XCTAssertEqual(chase.pathMoves + chase.causes.values.reduce(0) { $0 + $1.ticks }, chase.moveTicks)
        XCTAssertGreaterThan(chase.causes.values.reduce(0) { $0 + $1.stood }, 0)
    }

    // MARK: - Measurement

    func testSlowTierMeasureChaseOfFirstSeed() throws {
        try measure(seedIndex: 0)
    }

    func testSlowTierMeasureChaseOfSecondSeed() throws {
        try measure(seedIndex: 1)
    }

    func testSlowTierMeasureChaseOfThirdSeed() throws {
        try measure(seedIndex: 2)
    }

    /// Measures one seed and, when a table is asked for, stores what it found
    /// for the table of all seeds. Each seed is a test of its own because the
    /// runner limits the CPU time of a test, and the seeds together come close
    /// to that limit.
    private func measure(seedIndex: Int) throws {
        try skipUnlessSlowTier()
        let seeds = Array(DailyWorld.seeds.prefix(Self.seedCount))
        let seed = seeds[seedIndex]
        let tablePath = ProcessInfo.processInfo.environment["NOIRPX_CHASE_TABLE"]
        if let tablePath { try? FileManager.default.removeItem(at: Self.partURL(of: seed, beside: tablePath)) }
        var part = Part()
        for level in Self.levels {
            var run = try CaveRun(seed: seed, level: level, modifiers: .pacifist)
            for _ in 0..<Self.settleTicks { try run.advance(horizontal: 0, jump: false, heldJump: false) }
            let materials = { [simulation = run.simulation] (cell: CellPosition) in
                simulation.materialForGameplay(at: cell)
            }
            let terrain = Terrain(rect: run.worldCells, materialAt: materials)
            let spots = Self.playerSpots(terrain, above: run.exitBandY)
            var picked: [Case] = []
            for kind in Self.kinds {
                let walker = Walker(kind: kind, terrain: terrain)
                let scan = Self.scan(walker, spots: spots)
                part.scanned[kind, default: Picks()].chosen += scan.chosen
                part.scanned[kind, default: Picks()].unconnected += scan.unconnected
                for (bucket, pairs) in scan.pairs.enumerated() {
                    for pair in Self.evenlySpaced(pairs, count: Self.pairsPerBucket[bucket]) {
                        var found = Case(seed: seed, level: level, kind: kind, bucket: bucket,
                                         creature: pair.creature, player: pair.player)
                        found.solve(walker, agreement: &part.agreement)
                        picked.append(found)
                    }
                }
            }
            part.cases += try Self.chased(picked, in: run)
        }
        try Self.addStreamed(seed: seed, to: &part)

        // Only what holds for any day's caves: how many cases are solvable, how
        // long their routes are and what changes under a chaser are figures.
        XCTAssertEqual(part.agreement.disagreements, 0, "the walker copy left advanceAlongPath at height 1")
        for level in Self.levels {
            for kind in Self.kinds {
                XCTAssertTrue(part.cases.contains { $0.level == level && $0.kind == kind },
                              "no \(kind) case for seed \(seed) level \(level)")
            }
        }
        XCTAssertFalse(part.streamed.isEmpty)

        if let tablePath { try Self.store(part, of: seed, among: seeds, beside: tablePath) }
    }

    // MARK: - Parts

    private struct Picks: Codable {
        var chosen = 0
        var unconnected = 0
    }

    /// What the test of one seed measured.
    private struct Part: Codable {
        var cases: [Case] = []
        var agreement = Agreement()
        var scanned: [Creature.Kind: Picks] = [:]
        var streamed: [Case] = []
        var streamedRows: [[String]] = []
    }

    /// The tests of a run are processes of one parent, whose id is in the name.
    private static func partURL(of seed: UInt64, beside tablePath: String) -> URL {
        URL(fileURLWithPath: "\(tablePath).part-\(seed)-\(getppid())")
    }

    /// Stores the part of `seed`, then writes the tables if the parts of all
    /// `seeds` are there, and otherwise names the missing ones, on stdout and in
    /// a file because the unit test runner drops what a passing test prints.
    ///
    /// Parts stay on disk, as another test may still be reading them. Each test
    /// removes its own old part as it starts, so once all have run, the last to
    /// finish reads only parts of this run. Until a seed's test has started, a
    /// part that an earlier run with the same parent id left for it counts.
    private static func store(_ part: Part, of seed: UInt64, among seeds: [UInt64],
                              beside tablePath: String) throws {
        try JSONEncoder().encode(part).write(to: partURL(of: seed, beside: tablePath), options: .atomic)
        let urls = seeds.map { partURL(of: $0, beside: tablePath) }
        let missing = zip(seeds, urls).filter { !FileManager.default.fileExists(atPath: $0.1.path) }
        let note = URL(fileURLWithPath: tablePath + ".missing")
        guard missing.isEmpty else {
            let names = missing.map { "\($0.0)" }.joined(separator: ", ")
            let line = "CHASE: no table yet, missing the parts of seeds \(names)\n"
            print(line, terminator: "")
            try line.write(to: note, atomically: true, encoding: .utf8)
            return
        }
        let parts = try urls.map { try JSONDecoder().decode(Part.self, from: Data(contentsOf: $0)) }
        try writeTables(parts, seeds: seeds, to: tablePath)
        try? FileManager.default.removeItem(at: note)
    }

    private static func writeTables(_ parts: [Part], seeds: [UInt64], to path: String) throws {
        let cases = parts.flatMap(\.cases)
        var agreement = Agreement()
        var scanned: [Creature.Kind: Picks] = [:]
        for part in parts {
            agreement.comparisons += part.agreement.comparisons
            agreement.disagreements += part.agreement.disagreements
            for (kind, picks) in part.scanned {
                scanned[kind, default: Picks()].chosen += picks.chosen
                scanned[kind, default: Picks()].unconnected += picks.unconnected
            }
        }

        var table = Table()
        addCases(cases, seeds: seeds, scanned: scanned, agreement: agreement, to: &table)
        addOutcomes(cases, to: &table)
        addCauses(cases, to: &table)
        addStopRules(cases, scanned: scanned, to: &table)
        table.line(["streamed regions: seed", "band", "cases"] + heights.map { "H=\($0)" } + ["no opening"])
        for row in parts.flatMap(\.streamedRows) { table.line(row) }
        addSolvability("streamed all", parts.flatMap(\.streamed), to: &table)
        print(table.text)
        try table.text.write(toFile: path, atomically: true, encoding: .utf8)
    }

    // MARK: - Terrain and walker

    /// The materials of a rectangle of cells, read once; wall outside it.
    private struct Terrain {
        let rect: CellRect
        private let width: Int
        private let materials: [Material]

        var cellCount: Int { materials.count }

        func index(_ cell: CellPosition) -> Int? {
            rect.contains(cell) ? (cell.y - rect.minY) * width + cell.x - rect.minX : nil
        }

        init(rect: CellRect, materialAt: (CellPosition) -> Material) {
            self.rect = rect
            width = rect.maxX - rect.minX + 1
            var materials: [Material] = []
            materials.reserveCapacity(width * (rect.maxY - rect.minY + 1))
            for y in rect.minY...rect.maxY {
                for x in rect.minX...rect.maxX { materials.append(materialAt(CellPosition(x: x, y: y))) }
            }
            self.materials = materials
        }

        func material(at cell: CellPosition) -> Material {
            index(cell).map { materials[$0] } ?? .sanctuaryWall
        }
    }

    /// The moves of `Creature.pathMove` with the rows of a hop or a drop as a
    /// parameter. A hop of several rows also needs the cells it rises through,
    /// and a drop the cells it falls through; one row needs neither, so at one
    /// row these are exactly the walker's moves.
    private struct Walker {
        let kind: Creature.Kind
        let terrain: Terrain
        let width: Int
        let height: Int
        /// Per cell of the terrain: whether a body there is free of blocking
        /// and damaging cells, and whether it is also a safe footing.
        private var clear: [Bool] = []
        private var safe: [Bool] = []

        init(kind: Creature.Kind, terrain: Terrain) {
            self.kind = kind
            self.terrain = terrain
            width = species(for: kind).width
            height = species(for: kind).height
            let body = Creature(id: 1, kind: kind, position: CellPosition(x: 0, y: 0))
            let rect = terrain.rect
            for y in rect.minY...rect.maxY {
                for x in rect.minX...rect.maxX {
                    var open = true
                    for dy in 0..<height {
                        for dx in 0..<width where open {
                            let material = terrain.material(at: CellPosition(x: x + dx, y: y + dy))
                            open = !material.blocksCharacter && PathTerrainClass(material) != .damaging
                        }
                    }
                    clear.append(open)
                    safe.append(open && body.isSafeFooting(at: CellPosition(x: x, y: y),
                                                           bounds: Simulation.coordinateBounds,
                                                           materialAt: terrain.material))
                }
            }
        }

        func isSafe(_ position: CellPosition) -> Bool {
            terrain.index(position).map { safe[$0] } ?? false
        }

        func isClear(_ position: CellPosition) -> Bool {
            terrain.index(position).map { clear[$0] } ?? false
        }

        /// The nearest landing `rows` rows up (down when negative) within the
        /// body width in direction `step`.
        func hopLanding(from position: CellPosition, step: Int, rows: Int) -> CellPosition? {
            for lift in stride(from: 1, to: rows, by: 1)
            where !isClear(CellPosition(x: position.x, y: position.y + lift)) {
                return nil
            }
            for distance in 1...width {
                let x = position.x + step * distance
                guard isClear(CellPosition(x: x, y: max(position.y, position.y + rows))) else { break }
                let falls = stride(from: 1, to: -rows, by: 1)
                guard falls.allSatisfy({ isClear(CellPosition(x: x, y: position.y - $0)) }) else { continue }
                let landing = CellPosition(x: x, y: position.y + rows)
                if isSafe(landing) { return landing }
            }
            return nil
        }

        /// The move of the shipped walker: a walk, else a hop of one row.
        func move(from position: CellPosition, step: Int, climbing: Bool) -> CellPosition? {
            let walk = CellPosition(x: position.x + step, y: position.y)
            if isSafe(walk) { return walk }
            for rows in climbing ? [1, -1] : [-1, 1] {
                if let landing = hopLanding(from: position, step: step, rows: rows) { return landing }
            }
            return nil
        }

        func touches(_ position: CellPosition, playerAt player: CellPosition, margin: Int = 0) -> Bool {
            position.x - margin < player.x + FixtureCharacter.width && position.x + width + margin > player.x
                && position.y - margin < player.y + FixtureCharacter.height && position.y + height + margin > player.y
        }

        func centerDistance(_ position: CellPosition, playerAt player: CellPosition) -> Int {
            max(abs(position.x + width / 2 - player.x - FixtureCharacter.width / 2),
                abs(position.y + height / 2 - player.y - FixtureCharacter.height / 2))
        }

        /// Moves on the shortest route from `start` to a body overlapping the
        /// player's, hopping up to `up` rows and dropping up to `down`, or nil.
        /// A hop or drop is taken only where the walk is illegal.
        func route(from start: CellPosition, up: Int, down: Int, toPlayerAt player: CellPosition,
                   visit: (CellPosition) -> Void = { _ in }) -> Int? {
            var seen: Set<CellPosition> = [start]
            var frontier = [start]
            var moves = 0
            while !frontier.isEmpty {
                var next: [CellPosition] = []
                for position in frontier {
                    if touches(position, playerAt: player) { return moves }
                    visit(position)
                    for step in [-1, 1] {
                        var targets: [CellPosition] = []
                        let walk = CellPosition(x: position.x + step, y: position.y)
                        if isSafe(walk) {
                            targets.append(walk)
                        } else {
                            for rows in stride(from: -down, through: up, by: 1) where rows != 0 {
                                if let landing = hopLanding(from: position, step: step, rows: rows) {
                                    targets.append(landing)
                                }
                            }
                        }
                        for target in targets
                        where centerDistance(target, playerAt: player) <= CreatureChaseCaveMeasurementTests.routeRadius
                            && seen.insert(target).inserted {
                            next.append(target)
                        }
                    }
                }
                frontier = next
                moves += 1
            }
            return nil
        }

        /// A label per cell, equal for two clear body positions that moving
        /// through clear positions without gravity joins, zero elsewhere.
        func openings() -> [Int] {
            var labels = [Int](repeating: 0, count: terrain.cellCount)
            var label = 0
            var stack: [CellPosition] = []
            let rect = terrain.rect
            for y in rect.minY...rect.maxY {
                for x in rect.minX...rect.maxX {
                    let first = CellPosition(x: x, y: y)
                    guard isClear(first), let start = terrain.index(first), labels[start] == 0 else { continue }
                    label += 1
                    labels[start] = label
                    stack.append(first)
                    while let position = stack.popLast() {
                        for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                            let next = CellPosition(x: position.x + dx, y: position.y + dy)
                            if isClear(next), let index = terrain.index(next), labels[index] == 0 {
                                labels[index] = label
                                stack.append(next)
                            }
                        }
                    }
                }
            }
            return labels
        }

        /// The labels of the clear positions whose body overlaps the player.
        func labels(_ openings: [Int], at player: CellPosition) -> Set<Int> {
            var found: Set<Int> = []
            for y in (player.y - height + 1)..<(player.y + FixtureCharacter.height) {
                for x in (player.x - width + 1)..<(player.x + FixtureCharacter.width) {
                    if let index = terrain.index(CellPosition(x: x, y: y)), openings[index] != 0 {
                        found.insert(openings[index])
                    }
                }
            }
            return found
        }
    }

    /// Compares `Walker.move` with `advanceAlongPath` from one position.
    private struct Agreement: Codable {
        var comparisons = 0
        var disagreements = 0

        @discardableResult
        mutating func compare(_ walker: Walker, from position: CellPosition, step: Int,
                              climbing: Bool) -> CellPosition? {
            var creature = Creature(id: 1, kind: walker.kind, position: position)
            // Far enough to the side that the same-row handover cannot apply.
            let goal = CellPosition(x: position.x + walker.width / 2 + step * 64,
                                    y: position.y + (climbing ? 1 : -1))
            creature.currentPath = WaypointPath(waypoints: [goal], goal: goal, lastPathRequestTick: 0)
            let shipped = creature.advanceAlongPath(bounds: Simulation.coordinateBounds,
                                                    materialAt: walker.terrain.material)
            let copy = walker.move(from: position, step: step, climbing: climbing)
            comparisons += 1
            if shipped != copy { disagreements += 1 }
            return copy
        }
    }

    // MARK: - Scan

    private struct Pair {
        let creature: CellPosition
        let player: CellPosition
    }

    /// Places for a still player: a full floor under the body and nothing but
    /// open cells in it, on every `spotStride`th column above the exit band.
    private static func playerSpots(_ terrain: Terrain, above exitRow: Int) -> [CellPosition] {
        let rect = terrain.rect
        var spots: [CellPosition] = []
        for x in stride(from: rect.minX + spotStride, through: rect.maxX - spotStride, by: spotStride) {
            for y in (max(exitRow, rect.minY) + 1)...(rect.maxY - FixtureCharacter.height) {
                let floored = (0..<FixtureCharacter.width).allSatisfy {
                    terrain.material(at: CellPosition(x: x + $0, y: y - 1)).blocksCharacter
                }
                guard floored, (0..<FixtureCharacter.height).allSatisfy({ dy in
                    (0..<FixtureCharacter.width).allSatisfy { dx in
                        PathTerrainClass(terrain.material(at: CellPosition(x: x + dx, y: y + dy))) == .open
                    }
                }) else { continue }
                spots.append(CellPosition(x: x, y: y))
            }
        }
        return spots
    }

    /// For each player spot and rise bucket, one creature footing within the
    /// kind's detection radius, picked by a hash of the spot. A pick with no
    /// body-sized opening to the player is counted and left out.
    private static func scan(_ walker: Walker, spots: [CellPosition])
        -> (pairs: [[Pair]], chosen: Int, unconnected: Int) {
        let radius = species(for: walker.kind).detectionRadius
        var pairs = [[Pair]](repeating: [], count: riseBuckets.count)
        var chosen = 0
        var unconnected = 0
        let openings = walker.openings()
        for player in spots {
            var footings = [[CellPosition]](repeating: [], count: riseBuckets.count)
            for y in (player.y - radius)...(player.y + radius + FixtureCharacter.height) {
                guard let bucket = riseBuckets.firstIndex(where: { $0.rows.contains(abs(y - player.y)) }) else {
                    continue
                }
                for x in (player.x - radius)...(player.x + radius + FixtureCharacter.width) {
                    let position = CellPosition(x: x, y: y)
                    if walker.centerDistance(position, playerAt: player) <= radius,
                       !walker.touches(position, playerAt: player, margin: 1), walker.isSafe(position) {
                        footings[bucket].append(position)
                    }
                }
            }
            let hash = UInt(bitPattern: player.x &* 73_856_093 ^ player.y &* 19_349_663)
            let picks = footings.map { $0.isEmpty ? nil : $0[Int(hash % UInt($0.count))] }
            let reachable = walker.labels(openings, at: player)
            for (bucket, pick) in picks.enumerated() {
                guard let pick, let index = walker.terrain.index(pick) else { continue }
                chosen += 1
                if reachable.contains(openings[index]) {
                    pairs[bucket].append(Pair(creature: pick, player: player))
                } else {
                    unconnected += 1
                }
            }
        }
        return (pairs, chosen, unconnected)
    }

    private static func evenlySpaced<Element>(_ elements: [Element], count: Int) -> [Element] {
        guard elements.count > count else { return elements }
        return (0..<count).map { elements[(2 * $0 + 1) * elements.count / (2 * count)] }
    }

    // MARK: - Cases

    private struct Case: Codable {
        let seed: UInt64
        let level: Int
        let kind: Creature.Kind
        let bucket: Int
        let creature: CellPosition
        let player: CellPosition
        /// `routes[up - 1][down]`: whether a route exists.
        var routes: [[Bool]] = []
        /// Moves of the shortest route at the largest height.
        var moves: Int?
        /// Footings that search visits, and the rows between the lowest and
        /// the highest of them: all it can reach when it finds no route.
        var footings = 0
        var rows = 0
        var on = Chase()
        var off = Chase()

        func solvable(_ height: Int) -> Bool { routes[height - 1][height] }

        mutating func solve(_ walker: Walker, agreement: inout Agreement) {
            let heights = CreatureChaseCaveMeasurementTests.heights
            routes = heights.map { up in
                (0...heights.upperBound).map { down in
                    walker.route(from: creature, up: up, down: down, toPlayerAt: player) != nil
                }
            }
            var low = creature.y
            var high = creature.y
            moves = walker.route(from: creature, up: heights.upperBound, down: heights.upperBound,
                                 toPlayerAt: player) {
                footings += 1
                low = min(low, $0.y)
                high = max(high, $0.y)
            }
            rows = high - low
            var visited: [CellPosition] = []
            _ = walker.route(from: creature, up: 1, down: 1, toPlayerAt: player) { visited.append($0) }
            for position in visited {
                for step in [-1, 1] {
                    for climbing in [false, true] {
                        agreement.compare(walker, from: position, step: step, climbing: climbing)
                    }
                }
            }
        }
    }

    // MARK: - Chase

    private enum Cause: Int, CaseIterable, Codable {
        case handover, aimVertical, noLegalMove, pause, noRoute, verticalRule, searching, firstTick, frozen

        var name: String {
            switch self {
            case .handover: return "same-row handover to the fallback (normal)"
            case .aimVertical: return "move refused: aim straight above or below"
            case .noLegalMove: return "move refused: no legal walk or hop"
            case .pause: return "pause after a refused move"
            case .noRoute: return "no route within the search cost"
            case .verticalRule: return "route rejected by the 12-row vertical rule"
            case .searching: return "route exists, capped search not finished"
            case .firstTick: return "first chase tick, not asked yet"
            case .frozen: return "frozen or stunned"
            }
        }
    }

    private struct Spent: Codable {
        var ticks = 0
        var stood = 0
    }

    private struct Chase: Codable {
        var reachedTick: Int?
        var diedInHazard = false
        var diedOtherwise = false
        var hazardEntries = 0
        var gaveUp = false
        /// Movement ticks spent chasing.
        var moveTicks = 0
        var pathMoves = 0
        /// Movement ticks the fallback moved or held the creature, by cause.
        var causes: [Cause: Spent] = [:]
        var mismatches = 0
    }

    /// What a search with no node cap says about a request, by start and goal tile.
    private struct Verdicts {
        let region: CellRect
        private var known: [[Int]: Cause] = [:]

        init(region: CellRect) {
            self.region = region
        }

        mutating func cause(from start: CellPosition, to goal: CellPosition,
                            materialAt: (CellPosition) -> Material) -> Cause {
            let edge = NavigationGrid.tileEdge
            let key = [start.x / edge, start.y / edge, goal.x / edge, goal.y / edge]
            if let cause = known[key] { return cause }
            // The region rounded outward to whole tiles, as `CreaturePathing` does.
            let mask = ~(edge - 1)
            let origin = CellPosition(x: region.minX & mask, y: region.minY & mask)
            var pathfinder = Pathfinder(origin: origin,
                                        cellWidth: ((region.maxX + edge) & mask) - origin.x,
                                        cellHeight: ((region.maxY + edge) & mask) - origin.y,
                                        maxSearchNodesPerTick: 1_000_000)
            let request = PathRequest(requesterId: 1, start: start, goal: goal,
                                      costLimit: WaypointPath.searchCostLimit, movementMode: .ground)
            let region = region
            let result = pathfinder.step(tick: 1, requests: [request]) { cell in
                region.contains(cell) ? materialAt(cell) : .sanctuaryWall
            }[0]
            let cause: Cause
            if result.status == .found, let path = result.path {
                let level = path.allSatisfy { abs($0.y - path[0].y) <= WaypointPath.verticalReachCells }
                cause = level ? .searching : .verticalRule
            } else {
                cause = .noRoute
            }
            known[key] = cause
            return cause
        }
    }

    /// `cases` with both chases of each filled in, run side by side on copies
    /// of `base` that share nothing.
    private static func chased(_ cases: [Case], in base: CaveRun) throws -> [Case] {
        nonisolated(unsafe) let copies = (0..<cases.count * 2).map { _ in base.detachedCopy() }
        let results = Mutex<[Int: Result<Chase, any Error>]>([:])
        DispatchQueue.concurrentPerform(iterations: copies.count) { index in
            let item = cases[index / 2]
            let result = Result {
                try chase(copies[index], kind: item.kind, creature: item.creature, player: item.player,
                          pathing: index % 2 == 0, tickLimit: tickLimit)
            }
            results.withLock { $0[index] = result }
        }
        let chases = try results.withLock { done in try (0..<copies.count).map { try done[$0]!.get() } }
        return cases.enumerated().map { index, item in
            var item = item
            item.on = chases[2 * index]
            item.off = chases[2 * index + 1]
            return item
        }
    }

    /// One still player and one creature in `base`, until the creature
    /// attacks, dies or `tickLimit` passes.
    private static func chase(_ base: CaveRun, kind: Creature.Kind, creature: CellPosition, player: CellPosition,
                              pathing: Bool, tickLimit: Int) throws -> Chase {
        var run = base
        run.character = FixtureCharacter(position: player)
        XCTAssertNotNil(run.addCreature(kind: kind, at: creature))
        if !pathing { run.creaturePathing = nil }
        let extents = run.worldCells
        let size = SimulationGrid.chunkSize
        let center = CellPosition(x: player.x + FixtureCharacter.width / 2, y: player.y + FixtureCharacter.height / 2)
        let active = ChunkRegion(
            x: max(extents.minX, center.x - activeHalfWidth) / size...min(extents.maxX, center.x + activeHalfWidth) / size,
            y: max(extents.minY, center.y - activeHalfHeight) / size...min(extents.maxY, center.y + activeHalfHeight) / size)
        var verdicts = Verdicts(region: extents)
        var chase = Chase()
        var inHazard = false
        for tick in 1...tickLimit {
            let before = run.creatures[0]
            let moveTick = (before.phase + 1) % before.moveInterval == 0
            // The path the creature holds when it moves: this tick's search,
            // run ahead on a copy.
            var shadow = before
            if moveTick, var search = run.creaturePathing {
                let goal = CellPosition(x: run.character.position.x + FixtureCharacter.width / 2,
                                        y: run.character.position.y)
                var list = [shadow]
                search.step(tick: run.simulation.currentTick + 1, creatures: &list, target: goal,
                            materialAt: run.simulation.materialForGameplay)
                shadow = list[0]
            }
            try run.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: active)
            let after = run.creatures[0]
            let simulation = run.simulation
            let touching = after.bodyCells.contains {
                PathTerrainClass(simulation.materialForGameplay(at: $0)) == .damaging
            }
            if touching && !inHazard { chase.hazardEntries += 1 }
            inHazard = touching
            guard after.alive else {
                if after.health <= 0 { chase.diedInHazard = true } else { chase.diedOtherwise = true }
                return chase
            }
            if moveTick, after.state == .chase || after.state == .attack {
                chase.moveTicks += 1
                if after.statuses.movementBlocked {
                    record(.frozen, before, after, in: &chase)
                } else if after.currentPath != nil {
                    chase.pathMoves += 1
                    if pathing && shadow.currentPath == nil { chase.mismatches += 1 }
                } else if pathing {
                    let cause = fallbackCause(before: before, shadow: shadow, after: after,
                                              tick: simulation.currentTick, verdicts: &verdicts,
                                              materialAt: simulation.materialForGameplay, chase: &chase)
                    record(cause, before, after, in: &chase)
                }
            }
            if after.state == .attack {
                chase.reachedTick = tick
                return chase
            }
        }
        chase.gaveUp = run.creatures[0].state != .chase
        return chase
    }

    private static func record(_ cause: Cause, _ before: Creature, _ after: Creature, in chase: inout Chase) {
        chase.causes[cause, default: Spent()].ticks += 1
        if before.position == after.position { chase.causes[cause, default: Spent()].stood += 1 }
    }

    /// Why a chasing creature that holds no path after its move had none to
    /// follow, from the path it held when it moved (`shadow`).
    private static func fallbackCause(before: Creature, shadow: Creature, after: Creature, tick: UInt64,
                                      verdicts: inout Verdicts, materialAt: (CellPosition) -> Material,
                                      chase: inout Chase) -> Cause {
        let refused = after.pathGoal?.stalled == true
        if let path = shadow.currentPath {
            let reference = CellPosition(x: before.position.x + before.width / 2, y: before.position.y)
            let edge = NavigationGrid.tileEdge
            var index = path.currentIndex
            while index < path.waypoints.count - 1 {
                let waypoint = path.waypoints[index]
                let onward = (path.waypoints[index + 1].x - waypoint.x).signum()
                guard abs(reference.y - waypoint.y) <= WaypointPath.verticalReachCells,
                      reference.x / edge == waypoint.x / edge || (reference.x - waypoint.x) * onward > 0 else { break }
                index += 1
            }
            let last = index == path.waypoints.count - 1
            if refused {
                let aim = last ? path.goal : path.waypoints[index]
                return aim.x == reference.x ? .aimVertical : .noLegalMove
            }
            if !(last && reference.y == path.goal.y && reference.x / edge == path.goal.x / edge) {
                chase.mismatches += 1
            }
            return .handover
        }
        if refused { chase.mismatches += 1 }
        guard let hold = shadow.pathGoal else { return .firstTick }
        if hold.pausedUntilTick > tick { return .pause }
        return verdicts.cause(from: before.position, to: hold.goal, materialAt: materialAt)
    }

    // MARK: - Tables

    private struct Table {
        private(set) var text = ""

        mutating func line(_ cells: [String]) {
            text += "CHASE|" + cells.joined(separator: "|") + "\n"
        }
    }

    private static func percent(_ part: Int, _ whole: Int) -> String {
        whole == 0 ? "-" : String(format: "%.1f%%", 100 * Double(part) / Double(whole))
    }

    private static func addSolvability(_ title: String, _ cases: [Case], to table: inout Table) {
        table.line([title, "\(cases.count)"] + heights.map { height in "\(cases.filter { $0.solvable(height) }.count)" })
    }

    private static func addCases(_ cases: [Case], seeds: [UInt64], scanned: [Creature.Kind: Picks],
                                 agreement: Agreement, to table: inout Table) {
        table.line(["seeds"] + seeds.map(String.init))
        table.line(["walker copy against advanceAlongPath at height 1", "comparisons \(agreement.comparisons)",
              "disagreements \(agreement.disagreements)"])
        table.line(["case counts: seed", "level"] + kinds.map { "\($0)" })
        for seed in seeds {
            for level in levels {
                table.line(["\(seed)", "\(level)"] + kinds.map { kind in
                    "\(cases.filter { $0.seed == seed && $0.level == level && $0.kind == kind }.count)"
                })
            }
        }
        table.line(["solvable at hop and drop H", "cases"] + heights.map { "H=\($0)" })
        for seed in seeds { addSolvability("seed \(seed)", cases.filter { $0.seed == seed }, to: &table) }
        for level in levels { addSolvability("level \(level)", cases.filter { $0.level == level }, to: &table) }
        for kind in kinds { addSolvability("\(kind)", cases.filter { $0.kind == kind }, to: &table) }
        for (bucket, rise) in riseBuckets.enumerated() {
            addSolvability("rise \(rise.name)", cases.filter { $0.bucket == bucket }, to: &table)
        }
        addSolvability("all", cases, to: &table)
        table.line(["solvable cases by hop (row) and drop (column)"] + (0...heights.upperBound).map { "drop \($0)" })
        for up in heights {
            table.line(["hop \(up)"] + (0...heights.upperBound).map { down in
                "\(cases.filter { $0.routes[up - 1][down] }.count)"
            })
        }
        table.line(["solvable at H only with a drop"] + heights.map { height in
            "H=\(height): \(cases.filter { $0.solvable(height) && !$0.routes[height - 1][0] }.count)"
        })
        let unsolvable = cases.filter { !$0.solvable(heights.upperBound) }
        for (title, values) in [("footings", unsolvable.map(\.footings)), ("rows spanned", unsolvable.map(\.rows))] {
            let sorted = values.sorted()
            table.line(["reach of unsolvable cases at 4: \(title)",
                  "median \(sorted.isEmpty ? 0 : sorted[sorted.count / 2])", "max \(sorted.last ?? 0)"])
        }
        for kind in kinds {
            let counts = scanned[kind] ?? Picks()
            table.line(["scan picks with no opening to the player", "\(kind)",
                  "\(counts.unconnected) of \(counts.chosen)", percent(counts.unconnected, counts.chosen)])
        }
    }

    private static func addOutcomes(_ cases: [Case], to table: inout Table) {
        table.line(["outcome", "pathing", "cases", "reached", "reached unsolvable at 4", "hazard deaths", "other deaths",
              "hazard entries", "gave up", "path share of chase moves"])
        func row(_ title: String, _ cases: [Case]) {
            for (name, chases) in [("on", cases.map(\.on)), ("off", cases.map(\.off))] {
                let stray = zip(cases, chases).filter { !$0.0.solvable(heights.upperBound) && $0.1.reachedTick != nil }
                let moveTicks = chases.reduce(0) { $0 + $1.moveTicks }
                table.line([title, name, "\(cases.count)", "\(chases.filter { $0.reachedTick != nil }.count)",
                      "\(stray.count)", "\(chases.filter(\.diedInHazard).count)",
                      "\(chases.filter(\.diedOtherwise).count)", "\(chases.reduce(0) { $0 + $1.hazardEntries })",
                      "\(chases.filter(\.gaveUp).count)",
                      percent(chases.reduce(0) { $0 + $1.pathMoves }, moveTicks) + " of \(moveTicks)"])
            }
        }
        for kind in kinds { row("\(kind)", cases.filter { $0.kind == kind }) }
        for level in levels { row("level \(level)", cases.filter { $0.level == level }) }
        for (bucket, rise) in riseBuckets.enumerated() { row("rise \(rise.name)", cases.filter { $0.bucket == bucket }) }
        row("solvable at 4", cases.filter { $0.solvable(heights.upperBound) })
        row("all", cases)
        let longest = cases.map { ($0.moves ?? 0) * species(for: $0.kind).moveInterval }.max() ?? 0
        let slowest = cases.compactMap(\.on.reachedTick).max() ?? 0
        table.line(["tick limit \(tickLimit)", "longest shortest route \(longest) ticks", "latest attack on \(slowest)"])
    }

    private static func addCauses(_ cases: [Case], to table: inout Table) {
        let failing = cases.filter { $0.on.reachedTick == nil }
        let failingSolvable = failing.filter { $0.solvable(heights.upperBound) }
        // The shadow search reads the cells before the tick's material step,
        // the creature after it, so a changing cave may leave a few.
        table.line(["move ticks the path held at the move does not explain",
              "\(cases.reduce(0) { $0 + $1.on.mismatches })"])
        table.line(["fallback cause, pathing on", "ticks all cases", "stood still all", "ticks failing solvable",
              "stood still failing solvable", "failing solvable cases where it stood most",
              "failing unsolvable cases where it stood most"])
        func dominant(_ item: Case) -> Cause? {
            let stood = Cause.allCases.map { ($0, item.on.causes[$0]?.stood ?? 0) }
            guard let most = stood.map(\.1).max(), most > 0 else { return nil }
            return stood.first { $0.1 == most }?.0
        }
        func total(_ cause: Cause, _ cases: [Case], _ value: (Spent) -> Int) -> Int {
            cases.reduce(0) { $0 + value($1.on.causes[cause] ?? Spent()) }
        }
        let failingUnsolvable = failing.filter { !$0.solvable(heights.upperBound) }
        for cause in Cause.allCases {
            table.line([cause.name, "\(total(cause, cases, \.ticks))", "\(total(cause, cases, \.stood))",
                  "\(total(cause, failingSolvable, \.ticks))", "\(total(cause, failingSolvable, \.stood))",
                  "\(failingSolvable.filter { dominant($0) == cause }.count)",
                  "\(failingUnsolvable.filter { dominant($0) == cause }.count)"])
        }
        table.line(["never stood in the fallback", "-", "-", "-", "-",
              "\(failingSolvable.filter { dominant($0) == nil }.count)",
              "\(failingUnsolvable.filter { dominant($0) == nil }.count)"])
    }

    private static func addStopRules(_ cases: [Case], scanned: [Creature.Kind: Picks], to table: inout Table) {
        let top = heights.upperBound
        let solvable = cases.filter { $0.solvable(top) }
        let chosenHeight = heights.first { height in
            solvable.filter { $0.solvable(height) }.count * 10 >= solvable.count * 9
        } ?? top
        let failing = cases.filter { $0.on.reachedTick == nil }
        let failingSolvable = solvable.filter { $0.on.reachedTick == nil }.count
        let failingUnsolvable = failing.filter { !$0.solvable(top) }.count
        table.line(["H", "\(chosenHeight)", "\(solvable.filter { $0.solvable(chosenHeight) }.count) of \(solvable.count)"])
        table.line(["unsolvable at 4", "\(cases.count - solvable.count) of \(cases.count)"])
        table.line(["stop rule 1: solvable cases failing with pathing on", "\(failingSolvable) of \(solvable.count)",
              percent(failingSolvable, solvable.count),
              failingSolvable * 10 < solvable.count ? "triggers" : "does not trigger"])
        table.line(["stop rule 2: failing cases unsolvable at 4", "\(failingUnsolvable) of \(failing.count)",
              percent(failingUnsolvable, failing.count),
              failingUnsolvable * 2 > failing.count ? "triggers" : "does not trigger"])
        // The same rule if the picks with no opening had been kept as failing, unsolvable cases.
        let chosen = scanned.values.reduce(0) { $0 + $1.chosen }
        let unconnected = scanned.values.reduce(0) { $0 + $1.unconnected }
        let share = Double(unconnected) / Double(max(chosen, 1))
        let failingShare = Double(failing.count) / Double(max(cases.count, 1))
        let unsolvableShare = Double(failingUnsolvable) / Double(max(cases.count, 1))
        let all = (share + (1 - share) * unsolvableShare) / (share + (1 - share) * failingShare)
        table.line(["stop rule 2 counting the picks with no opening", String(format: "%.1f%%", 100 * all)])
    }

    /// Solvability only, on the generator's own cells around three gallery starts.
    private static func addStreamed(seed: UInt64, to part: inout Part) throws {
        var agreement = Agreement()
        let generator = StreamedWorldGenerator(seed: seed)
        for band in 0..<3 {
            let start = try StreamedRun.startPosition(.gallery(band: band), generator: generator)
            let rect = CellRect(minX: start.x - 256, minY: start.y - 128, maxX: start.x + 255, maxY: start.y + 127)
            let materials = generator.materials(in: rect)
            var index = 0
            // Row-major, the order `Terrain` reads.
            let terrain = Terrain(rect: rect) { _ in
                defer { index += 1 }
                return materials[index]
            }
            let spots = playerSpots(terrain, above: rect.minY)
            var found: [Case] = []
            var unconnected = 0
            var chosen = 0
            for kind in kinds {
                let walker = Walker(kind: kind, terrain: terrain)
                let scan = scan(walker, spots: spots)
                unconnected += scan.unconnected
                chosen += scan.chosen
                for (bucket, pairs) in scan.pairs.enumerated() {
                    for pair in evenlySpaced(pairs, count: pairsPerBucket[bucket]) {
                        var item = Case(seed: seed, level: 0, kind: kind, bucket: bucket,
                                        creature: pair.creature, player: pair.player)
                        item.solve(walker, agreement: &agreement)
                        found.append(item)
                    }
                }
            }
            part.streamedRows.append(["\(seed)", "\(band)", "\(found.count)"]
                + heights.map { height in "\(found.filter { $0.solvable(height) }.count)" }
                + ["\(unconnected) of \(chosen)"])
            part.streamed += found
        }
        XCTAssertEqual(agreement.disagreements, 0)
    }
}

extension Creature.Kind: Codable {}
