import XCTest
@testable import SimBenchmark
@testable import SimulationCore

/// `BodyShape` covers the cells of the body it stands for, and a run's tick
/// asks the witch's box instead of building a set of her cells.
final class BodyShapeTests: XCTestCase {
    func testCreatureShapeCoversItsBodyCells() {
        for kind in Creature.Kind.allCases {
            var creature = Creature(id: 1, kind: kind, position: CellPosition(x: 3, y: -2))
            let cells = Set(creature.bodyCells)
            XCTAssertFalse(cells.isEmpty, "\(kind)")
            let shape = creature.bodyShape
            if creature.segmentedBody == nil {
                guard case .box = shape else { return XCTFail("\(kind): \(shape)") }
            } else {
                guard case .segments = shape else { return XCTFail("\(kind): \(shape)") }
            }
            let xs = cells.map(\.x), ys = cells.map(\.y)
            for y in (ys.min()! - 2)...(ys.max()! + 2) {
                for x in (xs.min()! - 2)...(xs.max()! + 2) {
                    let cell = CellPosition(x: x, y: y)
                    XCTAssertEqual(shape.contains(cell), cells.contains(cell), "\(kind) \(cell)")
                }
            }
            creature.state = .dead
            XCTAssertEqual(creature.bodyShape, .empty, "\(kind)")
            XCTAssertFalse(creature.bodyShape.contains(creature.position), "\(kind)")
        }
    }

    func testRectsIntersectWhenTheyShareACell() {
        let rect = CellRect(minX: 0, minY: 0, maxX: 2, maxY: 1)
        for y in -3...4 {
            for x in -3...5 {
                let other = CellRect(minX: x, minY: y, maxX: x + 1, maxY: y + 1)
                var shared = false
                for cellY in 0...1 { for cellX in 0...2 where other.contains(CellPosition(x: cellX, y: cellY)) { shared = true } }
                XCTAssertEqual(rect.intersects(other), shared, "\(other)")
                XCTAssertEqual(other.intersects(rect), shared, "\(other)")
            }
        }
        XCTAssertFalse(rect.intersects(CellRect(minX: 1, minY: 0, maxX: 0, maxY: 1)), "a rect without columns has no cell")
    }

    /// A cave tick with a chasing creature and a falling hazard, and a
    /// streamed tick: none of their allocations has the size of the storage a
    /// set of the witch's cells ends with.
    func testARunTickBuildsNoSetOfTheWitchsCells() throws {
        let meter = try AllocationMeter(recordedSizeCapacity: 65_536)
        defer { meter.remove() }

        var floor: [CellPosition: Material] = [:]
        for x in 0..<128 { floor[CellPosition(x: x, y: 9)] = .sanctuaryWall }
        var cave = try CaveRun.authored(seed: 42, width: 128, height: 128, cells: floor,
                                        playerPosition: CellPosition(x: 60, y: 10))
        XCTAssertNotNil(cave.addCreature(kind: .crawler, at: CellPosition(x: 90, y: 10)))
        cave.biomeHazards = [BiomeHazard(id: 1, kind: .fallingIce, position: CellPosition(x: 20, y: 100),
                                         size: CellPosition(x: 1, y: 1), fallSpeed: 1, damage: 1)]
        for _ in 0..<5 { try cave.advance(horizontal: 0, jump: false) }

        var set: Set<CellPosition> = []
        _ = try meter.count { set = cave.character.bodyCells }
        XCTAssertEqual(set.count, FixtureCharacter.width * FixtureCharacter.height)
        let setStorage = try XCTUnwrap(meter.recordedSizes.max())
        XCTAssertGreaterThan(setStorage, UInt(set.count * MemoryLayout<CellPosition>.stride))

        _ = try meter.count { try cave.advance(horizontal: 0, jump: false) }
        XCTAssertFalse(meter.recordedSizesTruncated)
        XCTAssertFalse(meter.recordedSizes.contains(setStorage), "cave: \(meter.recordedSizes)")
        XCTAssertEqual(cave.creatures.count, 1)
        XCTAssertEqual(cave.biomeHazards.count, 1)

        let residency: (CellPosition) -> StreamedRun.Residency = { focus in
            let window = StreamedWorld.chunkWindow(around: focus, radius: StreamedWorld.simulatedRadius)
            return (window, Dictionary(uniqueKeysWithValues: window.positions.map { ($0, ChunkPriority.critical) }))
        }
        var streamed = try StreamedRun(seed: StreamedRunTests.seed, start: .spawnPad, residency: residency)
        for _ in 0..<5 { try streamed.advance(horizontal: 0, jump: false, residency: residency) }
        _ = try meter.count { try streamed.advance(horizontal: 0, jump: false, residency: residency) }
        XCTAssertFalse(meter.recordedSizesTruncated)
        XCTAssertFalse(meter.recordedSizes.contains(setStorage), "streamed: \(meter.recordedSizes)")
        XCTAssertEqual(streamed.world.ownerBody, streamed.character.bodyRect)
    }
}
