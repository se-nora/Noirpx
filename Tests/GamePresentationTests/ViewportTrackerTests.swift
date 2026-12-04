import XCTest
import GamePresentation
import SimulationCore

final class ViewportTrackerTests: XCTestCase {

    // MARK: - Bands

    func testPriorityHasExactlyFourCases() {
        func name(_ priority: ChunkPriority) -> String {
            switch priority {
            case .critical: "critical"
            case .high: "high"
            case .low: "low"
            case .frozen: "frozen"
            }
        }
        let priorities: [ChunkPriority] = [.critical, .high, .low, .frozen]
        XCTAssertEqual(priorities.map(name), ["critical", "high", "low", "frozen"])
    }

    func testBaseFixtureSeesOnlyOriginChunk() throws {
        XCTAssertEqual(try base(32, 32).visibleChunks, ChunkRegion(x: 0...0, y: 0...0))
    }

    func testFreshTrackerBandsAroundBaseFixture() throws {
        try assertVisible(base(32, 32), x: 0...0, y: 0...0)
        var tracker = ViewportTracker()
        let bands = tracker.update(viewport: try base(32, 32), region: region)

        assertBand(.critical, bands, (0, 0), (1, 0), (-1, -1), (1, 1))
        assertBand(.high, bands, (2, 0), (3, 0), (2, 2), (4, -4), (-4, 0))
        assertBand(.low, bands, (5, 0), (0, -5), (5, 5))
    }

    func testWideViewportBandsOnAllFourSides() throws {
        try assertVisible(wide(0, 0), x: -2...1, y: -1...0)
        var tracker = ViewportTracker()
        let bands = tracker.update(viewport: try wide(0, 0), region: region)

        let expected: [ChunkPriority] = [.critical, .critical, .high, .high, .low]
        let left = [-2, -3, -4, -6, -7]
        let right = [1, 2, 3, 5, 6]
        let bottom = [-1, -2, -3, -5, -6]
        let top = [0, 1, 2, 4, 5]
        for (index, priority) in expected.enumerated() {
            assertBand(priority, bands,
                       (left[index], 0), (right[index], 0), (0, bottom[index]), (0, top[index]))
        }
    }

    func testNegativeAndStraddlingCentres() throws {
        try assertVisible(base(-32, -32), x: -1...(-1), y: -1...(-1))
        var negative = ViewportTracker()
        let negativeBands = negative.update(viewport: try base(-32, -32), region: region)
        assertBand(.critical, negativeBands, (0, 0))
        assertBand(.high, negativeBands, (1, -1), (3, -1))
        assertBand(.low, negativeBands, (4, -1), (-6, -1))

        try assertVisible(base(31, 32), x: -1...0, y: 0...0)
        var left = ViewportTracker()
        let leftBands = left.update(viewport: try base(31, 32), region: region)
        assertBand(.critical, leftBands, (-2, 0), (1, 0))
        assertBand(.high, leftBands, (-5, 0), (4, 0))
        assertBand(.low, leftBands, (-6, 0), (5, 0))

        try assertVisible(base(33, 32), x: 0...1, y: 0...0)
        var right = ViewportTracker()
        let rightBands = right.update(viewport: try base(33, 32), region: region)
        assertBand(.critical, rightBands, (-1, 0), (2, 0))
        assertBand(.high, rightBands, (-4, 0), (5, 0))
        assertBand(.low, rightBands, (-5, 0), (6, 0))
    }

    // MARK: - Motion

    func testHorizontalMotionFreezesChunksBehind() throws {
        try assertVisible(base(33, 32), x: 0...1, y: 0...0)
        var tracker = ViewportTracker()
        _ = tracker.update(viewport: try base(32, 32), region: region)

        let forward = tracker.update(viewport: try base(33, 32), region: region)
        assertBand(.low, forward, (7, 0), (0, 5))
        assertBand(.frozen, forward, (-5, 0))

        let reversed = tracker.update(viewport: try base(32, 32), region: region)
        assertBand(.low, reversed, (-5, 0))
        assertBand(.frozen, reversed, (5, 0))
    }

    func testVerticalMotionFreezesChunksBehind() throws {
        try assertVisible(base(32, 33), x: 0...0, y: 0...1)
        var tracker = ViewportTracker()
        _ = tracker.update(viewport: try base(32, 32), region: region)

        let forward = tracker.update(viewport: try base(32, 33), region: region)
        assertBand(.low, forward, (0, 7), (5, 0))
        assertBand(.frozen, forward, (0, -5))

        let reversed = tracker.update(viewport: try base(32, 32), region: region)
        assertBand(.low, reversed, (0, -5))
        assertBand(.frozen, reversed, (0, 5))
    }

    func testFarthestAxisAndTies() throws {
        try assertVisible(base(33, 33), x: 0...1, y: 0...1)
        var tracker = ViewportTracker()
        _ = tracker.update(viewport: try base(32, 32), region: region)

        let bands = tracker.update(viewport: try base(33, 33), region: region)
        assertBand(.low, bands, (6, 6), (6, -5), (7, -5))
        assertBand(.frozen, bands, (-5, -5), (6, -6))
    }

    func testStillCameraFreezesOnThirtiethStillUpdate() throws {
        try assertVisible(base(32, 32), x: 0...0, y: 0...0)
        var tracker = ViewportTracker()
        let first = tracker.update(viewport: try base(32, 32), region: region)
        assertBand(.low, first, (5, 0), (-5, 0), (0, 5), (0, -5), (5, 5))

        for still in 1...29 {
            let bands = tracker.update(viewport: try base(32, 32), region: region)
            XCTAssertEqual(bands, first, "still update \(still)")
        }

        let settled = tracker.update(viewport: try base(32, 32), region: region)
        for position in region.positions {
            let expected = first[position] == .low ? .frozen : first[position]
            XCTAssertEqual(settled[position], expected, "\(position)")
        }
    }

    func testStillCountsArePerAxis() throws {
        try assertVisible(base(33, 33), x: 0...1, y: 0...1)
        try assertVisible(base(34, 33), x: 0...1, y: 0...1)
        try assertVisible(base(35, 33), x: 0...1, y: 0...1)
        var tracker = ViewportTracker()
        _ = tracker.update(viewport: try base(32, 32), region: region)
        _ = tracker.update(viewport: try base(33, 33), region: region)
        for _ in 1...10 {
            _ = tracker.update(viewport: try base(33, 33), region: region)
        }
        var bands = tracker.update(viewport: try base(34, 33), region: region)

        for _ in 1...18 {
            bands = tracker.update(viewport: try base(34, 33), region: region)
        }
        assertBand(.low, bands, (0, 6))

        bands = tracker.update(viewport: try base(34, 33), region: region)
        assertBand(.frozen, bands, (0, 6))
        assertBand(.low, bands, (6, 0), (6, 6))

        for _ in 1...10 {
            bands = tracker.update(viewport: try base(34, 33), region: region)
        }
        assertBand(.low, bands, (6, 0))

        bands = tracker.update(viewport: try base(34, 33), region: region)
        assertBand(.frozen, bands, (6, 0), (6, 6))

        // One cell of motion revives a settled axis at once; the other stays settled.
        bands = tracker.update(viewport: try base(35, 33), region: region)
        assertBand(.low, bands, (6, 0), (6, 6))
        assertBand(.frozen, bands, (-5, 0), (0, 6))
    }

    func testSlowMotionKeepsChunksAheadLow() throws {
        try assertVisible(base(32, 32), x: 0...0, y: 0...0)
        try assertVisible(base(92, 32), x: 0...1, y: 0...0)
        var tracker = ViewportTracker()
        var x = 32
        for call in 0...240 {
            if call >= 4, call % 4 == 0 { x += 1 }
            let bands = tracker.update(viewport: try base(x, 32), region: region)
            XCTAssertEqual(bands[ChunkPosition(x: 8, y: 0)], .low, "call \(call)")
            XCTAssertEqual(bands[ChunkPosition(x: -5, y: 0)], call < 4 ? .low : .frozen, "call \(call)")
            XCTAssertEqual(bands[ChunkPosition(x: 0, y: 5)], call < 30 ? .low : .frozen, "call \(call)")
        }
        XCTAssertEqual(x, 92)
    }

    // MARK: - Teleports

    func testTeleportResetsHeadings() throws {
        let jumps: [(to: (Int, Int), visible: ChunkRegion)] = [
            ((98, 33), ChunkRegion(x: 1...2, y: 0...1)),
            ((-32, 33), ChunkRegion(x: -1...(-1), y: 0...1)),
            ((33, 98), ChunkRegion(x: 0...1, y: 1...2)),
            ((33, -32), ChunkRegion(x: 0...1, y: -1...(-1)))
        ]
        for jump in jumps {
            let target = try base(jump.to.0, jump.to.1)
            let visible = jump.visible
            XCTAssertEqual(target.visibleChunks, visible)
            let far = [
                (visible.x.lowerBound - 5, visible.y.lowerBound),
                (visible.x.upperBound + 5, visible.y.lowerBound),
                (visible.x.lowerBound, visible.y.lowerBound - 5),
                (visible.x.lowerBound, visible.y.upperBound + 5)
            ]

            var tracker = ViewportTracker()
            _ = tracker.update(viewport: try base(32, 32), region: region)
            let moving = tracker.update(viewport: try base(33, 33), region: region)
            assertBand(.frozen, moving, (-5, 0), (0, -5))

            let jumped = tracker.update(viewport: target, region: region)
            for position in far { assertBand(.low, jumped, position) }
            for _ in 1...29 {
                let bands = tracker.update(viewport: target, region: region)
                for position in far { assertBand(.low, bands, position) }
            }
            let settled = tracker.update(viewport: target, region: region)
            for position in far { assertBand(.frozen, settled, position) }
        }
    }

    func testSixtyFourCellMoveIsOrdinaryMotion() throws {
        try assertVisible(base(97, 33), x: 1...2, y: 0...1)
        var tracker = ViewportTracker()
        _ = tracker.update(viewport: try base(32, 32), region: region)
        _ = tracker.update(viewport: try base(33, 33), region: region)

        let bands = tracker.update(viewport: try base(97, 33), region: region)
        assertBand(.low, bands, (7, 0), (1, 6))
        assertBand(.frozen, bands, (-4, 0), (1, -5))
    }

    func testTeleportResetsStillCountAndPreviousCentre() throws {
        try assertVisible(base(97, 32), x: 1...2, y: 0...0)
        try assertVisible(base(98, 32), x: 1...2, y: 0...0)

        var still = ViewportTracker()
        for _ in 0...29 {
            _ = still.update(viewport: try base(32, 32), region: region)
        }
        for update in 0...29 {
            let bands = still.update(viewport: try base(97, 32), region: region)
            XCTAssertEqual(bands[ChunkPosition(x: 1, y: 5)], .low, "update \(update)")
        }
        let settled = still.update(viewport: try base(97, 32), region: region)
        assertBand(.frozen, settled, (1, 5))

        var moving = ViewportTracker()
        _ = moving.update(viewport: try base(32, 32), region: region)
        _ = moving.update(viewport: try base(97, 32), region: region)
        let bands = moving.update(viewport: try base(98, 32), region: region)
        assertBand(.low, bands, (7, 0))
        assertBand(.frozen, bands, (-4, 0))
    }

    // MARK: - Regions and limits

    func testResultCoversExactlyTheRegion() throws {
        let regions = [
            ChunkRegion(x: 0...0, y: 0...0),
            ChunkRegion(x: -8...8, y: -7...7),
            ChunkRegion(x: 20...24, y: 30...33),
            ChunkRegion(x: -20...(-10), y: -20...(-10))
        ]
        for queried in regions {
            var tracker = ViewportTracker()
            let bands = tracker.update(viewport: try base(32, 32), region: queried)
            XCTAssertEqual(Set(bands.keys), Set(queried.positions))
        }
    }

    func testRegionDoesNotAffectState() throws {
        let small = ChunkRegion(x: -6...(-4), y: 0...6)
        let disjoint = ChunkRegion(x: 100...101, y: 100...101)
        var full = ViewportTracker()
        var partial = ViewportTracker()
        var elsewhere = ViewportTracker()
        for (x, y) in [(32, 32), (33, 33), (34, 33), (34, 33), (99, 33), (98, 33)] {
            let viewport = try base(x, y)
            let fullBands = full.update(viewport: viewport, region: region)
            let smallBands = partial.update(viewport: viewport, region: small)
            _ = elsewhere.update(viewport: viewport, region: disjoint)
            for position in small.positions {
                XCTAssertEqual(smallBands[position], fullBands[position], "\(position)")
            }
        }
        let next = try base(98, 34)
        let expected = full.update(viewport: next, region: region)
        XCTAssertEqual(partial.update(viewport: next, region: region), expected)
        XCTAssertEqual(elsewhere.update(viewport: next, region: region), expected)
    }

    func testExtremeChunkCoordinates() throws {
        for (centerX, centerY) in [(32, 32), (1_000_000, 1_000_000), (-1_000_000, -1_000_000)] {
            for x in [Int.min, Int.max] {
                for y in [Int.min, Int.max] {
                    var tracker = ViewportTracker()
                    let bands = tracker.update(viewport: try base(centerX, centerY),
                                               region: ChunkRegion(x: x...x, y: y...y))
                    XCTAssertEqual(bands, [ChunkPosition(x: x, y: y): .low])
                }
            }
        }

        for (x, expected) in [(Int.max, ChunkPriority.low), (Int.min, .frozen)] {
            let queried = ChunkRegion(x: x...x, y: 0...0)
            var tracker = ViewportTracker()
            _ = tracker.update(viewport: try base(32, 32), region: queried)
            let bands = tracker.update(viewport: try base(33, 32), region: queried)
            XCTAssertEqual(bands, [ChunkPosition(x: x, y: 0): expected])
        }
    }

    func testCoordinateLimitCentres() throws {
        try assertVisible(base(1_000_000, 1_000_000), x: 15_624...15_625, y: 15_624...15_625)
        var upper = ViewportTracker()
        let upperBands = upper.update(viewport: try base(1_000_000, 1_000_000),
                                      region: ChunkRegion(x: 15_610...15_640, y: 15_625...15_625))
        assertBand(.critical, upperBands, (15_626, 15_625))
        assertBand(.high, upperBands, (15_627, 15_625), (15_629, 15_625))
        assertBand(.low, upperBands, (15_630, 15_625), (15_619, 15_625))

        try assertVisible(base(-1_000_000, -1_000_000),
                          x: -15_626...(-15_625), y: -15_626...(-15_625))
        var lower = ViewportTracker()
        let lowerBands = lower.update(viewport: try base(-1_000_000, -1_000_000),
                                      region: ChunkRegion(x: -15_640...(-15_610), y: -15_626...(-15_626)))
        assertBand(.critical, lowerBands, (-15_627, -15_626))
        assertBand(.high, lowerBands, (-15_628, -15_626), (-15_630, -15_626))
        assertBand(.low, lowerBands, (-15_631, -15_626), (-15_620, -15_626))
    }

    // MARK: - Seeded walks

    func testSeededCameraWalks() throws {
        var sawLow = false
        var sawFrozen = false
        for seed in UInt64(0)...15 {
            var generator = WalkGenerator(state: seed)
            let isOdd = seed % 2 == 1
            var center = CellPosition(x: generator.value(in: -2_000...2_000),
                                      y: generator.value(in: -2_000...2_000))
            if isOdd {
                // Odd seeds start with a negative centre on both axes.
                center = CellPosition(x: -max(1, abs(center.x)), y: -max(1, abs(center.y)))
                XCTAssertTrue(center.x < 0 && center.y < 0, "seed \(seed)")
            }
            var velocity = (x: 0, y: 0)
            var lastDelta = (x: 0, y: 0)
            var stillX = 0
            var stillY = 0
            var headingX = HeadingModel()
            var headingY = HeadingModel()
            var longestStop = 0
            var sawReversal = false
            var sawTeleport = false
            var tracker = ViewportTracker()
            var twin = ViewportTracker()

            for update in 0..<240 {
                if update > 0 {
                    if update % 10 == 1 {
                        velocity = (generator.value(in: -8...8), generator.value(in: -8...8))
                    }
                    if update == 120 { velocity = (-velocity.x, -velocity.y) }
                    var step = (40..<75).contains(update) ? (x: 0, y: 0) : velocity
                    if update == 160 {
                        let sign = generator.value(in: 0...1) == 0 ? -1 : 1
                        let jump = sign * generator.value(in: 65...2_000)
                        step = generator.value(in: 0...1) == 0 ? (x: jump, y: 0) : (x: 0, y: jump)
                    }
                    let next = CellPosition(x: clamped(center.x + step.x), y: clamped(center.y + step.y))
                    let delta = (x: next.x - center.x, y: next.y - center.y)
                    center = next

                    if abs(delta.x) > 64 || abs(delta.y) > 64 {
                        sawTeleport = true
                        stillX = 0
                        stillY = 0
                        headingX = HeadingModel()
                        headingY = HeadingModel()
                    } else {
                        headingX.record(delta: delta.x)
                        headingY.record(delta: delta.y)
                        if delta.x * lastDelta.x < 0 || delta.y * lastDelta.y < 0 { sawReversal = true }
                        stillX = delta.x == 0 ? stillX + 1 : 0
                        stillY = delta.y == 0 ? stillY + 1 : 0
                    }
                    lastDelta = delta
                    longestStop = max(longestStop, min(stillX, stillY))
                }

                let viewport = try isOdd ? wide(center.x, center.y) : base(center.x, center.y)
                let visible = viewport.visibleChunks
                let queried = ChunkRegion(x: (visible.x.lowerBound - 8)...(visible.x.upperBound + 8),
                                          y: (visible.y.lowerBound - 8)...(visible.y.upperBound + 8))
                let bands = tracker.update(viewport: viewport, region: queried)
                let twinBands = twin.update(viewport: viewport, region: queried)

                var failure = bands == twinBands ? nil : "trackers differ"
                let visiblePositions = visible.positions
                for position in queried.positions {
                    var distance = Int.max
                    for seen in visiblePositions {
                        distance = min(distance, max(abs(position.x - seen.x), abs(position.y - seen.y)))
                    }
                    let priority = bands[position]
                    let matches: Bool
                    if distance <= 1 {
                        matches = priority == .critical
                    } else if distance <= 4 {
                        matches = priority == .high
                    } else {
                        let gapX = signedGap(position.x, visible.x)
                        let gapY = signedGap(position.y, visible.y)
                        let approaching = (abs(gapX) == distance && headingX.permits(gapX))
                            || (abs(gapY) == distance && headingY.permits(gapY))
                        matches = priority == (approaching ? .low : .frozen)
                    }
                    if !matches {
                        failure = "\(position) at distance \(distance) is \(String(describing: priority))"
                    }
                    if priority == .low { sawLow = true }
                    if priority == .frozen { sawFrozen = true }
                }
                XCTAssertNil(failure, "seed \(seed) update \(update)")
            }

            XCTAssertGreaterThanOrEqual(longestStop, 30, "seed \(seed)")
            XCTAssertTrue(sawReversal, "seed \(seed)")
            XCTAssertTrue(sawTeleport, "seed \(seed)")
        }
        XCTAssertTrue(sawLow)
        XCTAssertTrue(sawFrozen)
    }

    // MARK: - Helpers

    private struct WalkGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state >> 33
        }

        mutating func value(in range: ClosedRange<Int>) -> Int {
            range.lowerBound + Int(next() % UInt64(range.count))
        }
    }

    /// Oracle-side per-axis heading model built only from the walk's own centre
    /// deltas. `heading` is nil (unknown), -1, 0 (none) or +1.
    private struct HeadingModel {
        var heading: Int?
        var still = 0

        mutating func record(delta: Int) {
            if delta != 0 {
                heading = delta < 0 ? -1 : 1
                still = 0
            } else {
                still += 1
                if still >= 30 { heading = 0 }
            }
        }

        func permits(_ gap: Int) -> Bool {
            guard let heading else { return true }
            return heading != 0 && (heading < 0) == (gap < 0)
        }
    }

    private func signedGap(_ coordinate: Int, _ visible: ClosedRange<Int>) -> Int {
        if coordinate < visible.lowerBound { return coordinate - visible.lowerBound }
        if coordinate > visible.upperBound { return coordinate - visible.upperBound }
        return 0
    }

    private let region = ChunkRegion(x: -12...12, y: -12...12)

    private func base(_ x: Int, _ y: Int) throws -> FixtureViewport {
        try XCTUnwrap(FixtureViewport(drawableWidth: 64, drawableHeight: 64,
                                      center: CellPosition(x: x, y: y), longEdgeCells: 64))
    }

    private func wide(_ x: Int, _ y: Int) throws -> FixtureViewport {
        try XCTUnwrap(FixtureViewport(drawableWidth: 256, drawableHeight: 128,
                                      center: CellPosition(x: x, y: y), longEdgeCells: 256))
    }

    private func clamped(_ coordinate: Int) -> Int {
        min(max(coordinate, Simulation.coordinateBounds.lowerBound), Simulation.coordinateBounds.upperBound)
    }

    private func assertVisible(_ viewport: FixtureViewport, x: ClosedRange<Int>, y: ClosedRange<Int>,
                               line: UInt = #line) {
        XCTAssertEqual(viewport.visibleChunks, ChunkRegion(x: x, y: y), line: line)
    }

    private func assertBand(_ expected: ChunkPriority, _ bands: [ChunkPosition: ChunkPriority],
                            _ positions: (Int, Int)..., line: UInt = #line) {
        for (x, y) in positions {
            XCTAssertEqual(bands[ChunkPosition(x: x, y: y)], expected, "(\(x), \(y))", line: line)
        }
    }
}
