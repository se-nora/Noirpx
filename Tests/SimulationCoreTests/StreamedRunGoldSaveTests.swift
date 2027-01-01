import GamePersistence
import GamePresentation
@testable import SimulationCore
import XCTest

/// The gold section of a streamed run save: what it restores, the run it
/// resumes, and one rejection for every invalid field.
final class StreamedRunGoldSaveTests: XCTestCase {
    private let seed = StreamedRunTests.seed
    private let codec = StreamedRunCodec()
    private typealias Encoded = (bytes: [UInt8], offsets: [StreamedRunSaveSection: Int])

    private static let headerByteCount = 20
    private static let pickupByteCount = 22

    // MARK: - Round trip and resume

    func testRoundTripKeepsTotalPickupsNextIdAndSidecar() throws {
        var camera = StreamedRunCamera()
        let fresh = try makeRun(camera: &camera)
        var run = try rebuilt(fresh, gold: farGold(from: fresh, total: 41))
        try assertRoundTrips(run)

        let origin = run.character.position
        for y in (origin.y - 1)...(origin.y + FixtureCharacter.height) {
            for x in (origin.x - 1)...(origin.x + FixtureCharacter.width) {
                let cell = CellPosition(x: x, y: y)
                XCTAssertTrue(try run.paint(run.character.contains(cell) ? .lava : .solid, at: cell), "\(cell)")
            }
        }
        run.testSetHealth(1)
        try step(&run, camera: &camera)
        XCTAssertEqual(run.vitals.outcome, .died)
        XCTAssertGreaterThanOrEqual(run.runGold, 41)
        XCTAssertFalse(run.pickups.isEmpty, "a dead run holds drops too")
        try assertRoundTrips(run)
    }

    func testReloadAfterCollectionPaysNothingAgain() throws {
        var camera = StreamedRunCamera()
        var run = try makeRun(camera: &camera)
        let cell = CellPosition(x: run.character.position.x - 1, y: run.character.position.y)
        // A floor wide enough that the gold powder cannot slide off its cell.
        for x in (cell.x - 2)...(cell.x + 1) {
            XCTAssertTrue(try run.paint(.solid, at: CellPosition(x: x, y: cell.y - 1)))
        }
        XCTAssertTrue(try run.paint(.gold, at: cell))
        try step(&run, camera: &camera)
        XCTAssertEqual(run.contactMaterial(at: cell), .gold)
        let before = run.runGold

        try step(&run, camera: &camera)
        XCTAssertEqual(run.runGold, before + 1)
        XCTAssertEqual(run.contactMaterial(at: cell), .empty)

        var restored = try codec.decode(try encode(run)).run
        restored.testDisableCreatures()
        XCTAssertEqual(restored.runGold, before + 1)
        for _ in 0..<5 {
            try step(&restored, camera: &camera)
            XCTAssertEqual(restored.runGold, before + 1)
            XCTAssertEqual(restored.contactMaterial(at: cell), .empty)
        }
    }

    func testResumedRunMatchesTheUninterruptedRunForSixtyTicks() throws {
        var camera = StreamedRunCamera()
        var fresh = try makeRun(camera: &camera)
        let body = fresh.character.bodyRect
        let column = fresh.character.cameraCenter.x
        for y in (body.maxY + 1)...(body.maxY + 20) {
            XCTAssertTrue(try fresh.paint(.empty, at: CellPosition(x: column, y: y)))
        }
        try step(&fresh, camera: &camera)
        let falling = CellPosition(x: column, y: body.maxY + 20)
        let gold = StreamedGold(total: 5, pickups: [
            PickupEntity(id: 2, drop: .gold(amount: 7), position: falling),
            PickupEntity(id: 4, drop: .gold(amount: 9), position: CellPosition(x: column + 40, y: falling.y),
                         remainingTicks: 30),
        ], nextPickupId: 8)
        var uninterrupted = try rebuilt(fresh, gold: gold)
        for _ in 0..<5 {
            try step(&uninterrupted, camera: &camera)
        }
        XCTAssertEqual(uninterrupted.pickups.count, 2, "saved while both drops lie in the world")

        var resumed = try codec.decode(try encode(uninterrupted)).run
        resumed.testDisableCreatures()
        var resumedCamera = camera
        for tick in 0..<60 {
            try step(&uninterrupted, camera: &camera)
            try step(&resumed, camera: &resumedCamera)
            XCTAssertEqual(resumed.runGold, uninterrupted.runGold, "tick \(tick)")
            XCTAssertEqual(resumed.gold, uninterrupted.gold, "tick \(tick)")
        }
        XCTAssertEqual(uninterrupted.runGold, 12, "the falling drop was collected")
        XCTAssertTrue(uninterrupted.pickups.isEmpty, "the other drop expired")
    }

    // MARK: - Layout and limits

    func testLargestGoldSectionIs548BytesAndRoundTrips() throws {
        var camera = StreamedRunCamera()
        let cells = StreamedWorld.worldCells
        let firstId = UInt64.max - UInt64(CaveRun.maxLivePickups)
        let pickups = (0..<CaveRun.maxLivePickups).map { index in
            PickupEntity(id: firstId + UInt64(index), drop: .gold(amount: Int(UInt32.max)),
                         position: index.isMultiple(of: 2) ? CellPosition(x: cells.minX, y: cells.minY)
                                                           : CellPosition(x: cells.maxX, y: cells.maxY))
        }
        let gold = StreamedGold(total: Int.max, pickups: pickups, nextPickupId: UInt64.max)
        let run = try rebuilt(try makeRun(camera: &camera), gold: gold)

        let encoded = try encodeWithSectionOffsets(run)
        XCTAssertEqual(encoded.offsets[.killed]! - encoded.offsets[.gold]!, 548)
        let decoded = try codec.decode(encoded.bytes).run
        XCTAssertEqual(decoded.gold, gold)
        XCTAssertEqual(try encode(decoded), encoded.bytes)
    }

    func testRejectsEveryInvalidGoldField() throws {
        let encoded = try twoPickupEncoding()
        let cells = StreamedWorld.worldCells
        let first = Self.headerByteCount
        let second = first + Self.pickupByteCount
        let cases: [(offset: Int, bytes: [UInt8], field: StreamedRunGoldField, label: String)] = [
            (0, little(UInt64(Int64.max) + 1), .total, "total above Int64.max"),
            (0, little(UInt64.max), .total, "largest total"),
            (8, little(UInt64(0)), .nextPickupId, "next id 0"),
            (8, little(UInt64(5)), .nextPickupId, "next id of a live drop"),
            (16, little(UInt32(CaveRun.maxLivePickups + 1)), .pickupCount, "25 drops"),
            (first, little(UInt64(0)), .pickupOrder, "id 0"),
            (second, little(UInt64(3)), .pickupOrder, "repeated id"),
            (second, little(UInt64(2)), .pickupOrder, "descending id"),
            (first + 8, little(UInt32(0)), .amount, "amount 0"),
            (first + 12, little(Int32(cells.minX - 1)), .position, "left of the world"),
            (first + 12, little(Int32(cells.maxX + 1)), .position, "right of the world"),
            (second + 16, little(Int32(cells.minY - 1)), .position, "below the world"),
            (second + 16, little(Int32(cells.maxY + 1)), .position, "above the world"),
            (first + 20, little(UInt16(0)), .remainingTicks, "no tick left"),
            (first + 20, little(UInt16(PickupEntity.lifetimeTicks + 1)), .remainingTicks, "past the lifetime"),
        ]
        let goldStart = encoded.offsets[.gold]!
        // Enough bytes for 25 drops, so the count is refused, not the length.
        let padding = [UInt8](repeating: 0, count: (CaveRun.maxLivePickups - 1) * Self.pickupByteCount)
        for (offset, bytes, field, label) in cases {
            var patched = encoded.bytes
            patched.replaceSubrange(goldStart + offset..<goldStart + offset + bytes.count, with: bytes)
            if field == .pickupCount {
                patched += padding
            }
            assertDecodeThrows(patched, .invalidGold(field), label)
        }
        XCTAssertEqual(Set(cases.map(\.field)), Set(StreamedRunGoldField.allCases), "every field has a rejection")

        var noDrops = Array(encoded.bytes[..<goldStart])
        noDrops += little(UInt64(0)) + little(UInt64(0)) + little(UInt32(0))
        assertDecodeThrows(noDrops, .invalidGold(.nextPickupId), "next id 0 without drops")
    }

    func testRejectsTruncatedAndOverlongGoldSection() throws {
        let encoded = try twoPickupEncoding()
        let goldStart = encoded.offsets[.gold]!
        let goldEnd = encoded.offsets[.killed]!
        XCTAssertEqual(goldEnd - goldStart, Self.headerByteCount + 2 * Self.pickupByteCount)
        for cut in goldStart..<goldEnd {
            assertDecodeThrows(Array(encoded.bytes[..<cut]), .truncated(.gold), "cut at gold byte \(cut - goldStart)")
        }
        assertDecodeThrows(encoded.bytes + [0], .trailingBytes(1))
        var overcounted = encoded.bytes
        overcounted.replaceSubrange(goldStart + 16..<goldStart + 20, with: little(UInt32.max))
        assertDecodeThrows(overcounted, .truncated(.gold), "a count above the bytes")
    }

    func testEncodeRefusesInvalidGold() throws {
        var camera = StreamedRunCamera()
        let run = try makeRun(camera: &camera)
        let position = CellPosition(x: run.spawn.x, y: run.spawn.y)
        func pickup(_ id: UInt64 = 1, drop: LootDrop = .gold(amount: 1), at cell: CellPosition? = nil,
                    ticks: Int = 1) -> PickupEntity {
            PickupEntity(id: id, drop: drop, position: cell ?? position, remainingTicks: ticks)
        }
        func gold(_ pickups: [PickupEntity], total: Int = 0, next: UInt64 = 100) -> StreamedGold {
            StreamedGold(total: total, pickups: pickups, nextPickupId: next)
        }
        let outside = CellPosition(x: StreamedWorld.worldCells.maxX + 1, y: position.y)
        let tooMany = (1...UInt64(CaveRun.maxLivePickups + 1)).map { pickup($0) }
        let cases: [(gold: StreamedGold, field: StreamedRunGoldField, label: String)] = [
            (gold([], total: -1), .total, "negative total"),
            (gold([], next: 0), .nextPickupId, "next id 0"),
            (gold([pickup(4)], next: 4), .nextPickupId, "next id of a live drop"),
            (gold(tooMany), .pickupCount, "25 drops"),
            (gold([pickup(2), pickup(1)]), .pickupOrder, "descending ids"),
            (gold([pickup(drop: .gold(amount: 0))]), .amount, "amount 0"),
            (gold([pickup(drop: .gold(amount: Int(UInt32.max) + 1))]), .amount, "amount above UInt32"),
            (gold([pickup(drop: .flask(FlaskFill(material: .water, cells: 1)))]), .amount, "not gold"),
            (gold([pickup(at: outside)]), .position, "outside the world"),
            (gold([pickup(ticks: 0)]), .remainingTicks, "no tick left"),
            (gold([pickup(ticks: PickupEntity.lifetimeTicks + 1)]), .remainingTicks, "past the lifetime"),
        ]
        for (invalid, field, label) in cases {
            let broken = try rebuilt(run, gold: invalid)
            XCTAssertThrowsError(try encode(broken), label) {
                XCTAssertEqual($0 as? StreamedRunSaveError, .invalidGold(field), label)
            }
        }
    }

    // MARK: - Fixtures

    /// A fresh run without creatures, a few ticks old.
    private func makeRun(camera: inout StreamedRunCamera) throws -> StreamedRun {
        var run = try StreamedRun(seed: seed) { camera.residency(focus: $0) }
        run.testDisableCreatures()
        for _ in 0..<3 {
            try step(&run, camera: &camera)
        }
        return run
    }

    private func step(_ run: inout StreamedRun, camera: inout StreamedRunCamera) throws {
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
    }

    /// `run` with `gold`, through the restore hooks, without creatures.
    private func rebuilt(_ run: StreamedRun, gold: StreamedGold) throws -> StreamedRun {
        var rebuilt = try StreamedRun(restoring: run.start, world: run.world, character: run.character,
                                      vitals: run.vitals, usedSanctuaries: run.usedSanctuaries, gold: gold,
                                      killed: run.creaturePopulation.killed)
        rebuilt.testDisableCreatures()
        return rebuilt
    }

    /// Two drops far enough from the character to stay uncollected.
    private func farGold(from run: StreamedRun, total: Int) -> StreamedGold {
        let position = CellPosition(x: run.spawn.x + 40, y: run.spawn.y + 20)
        return StreamedGold(total: total, pickups: [
            PickupEntity(id: 3, drop: .gold(amount: 2), position: position),
            PickupEntity(id: 5, drop: .gold(amount: 6), position: CellPosition(x: position.x + 1, y: position.y),
                         remainingTicks: 12),
        ], nextPickupId: 6)
    }

    private func twoPickupEncoding() throws -> Encoded {
        var camera = StreamedRunCamera()
        let run = try makeRun(camera: &camera)
        return try encodeWithSectionOffsets(rebuilt(run, gold: farGold(from: run, total: 41)))
    }

    private func assertRoundTrips(_ run: StreamedRun, line: UInt = #line) throws {
        let bytes = try encode(run)
        let decoded = try codec.decode(bytes).run
        XCTAssertEqual(try encode(decoded), bytes, line: line)
        XCTAssertEqual(decoded.gold.total, run.gold.total, line: line)
        XCTAssertEqual(decoded.gold.pickups, run.gold.pickups, line: line)
        XCTAssertEqual(decoded.gold.nextPickupId, run.gold.nextPickupId, line: line)
        let metadata = SaveSlotMetadata.from(run: decoded, slot: 1, date: Date(timeIntervalSince1970: 0),
                                             fileSize: bytes.count)
        XCTAssertEqual(metadata.runGold, run.runGold, line: line)
    }

    private func encode(_ run: StreamedRun) throws -> [UInt8] {
        try codec.encode(run, wands: .streamedRunStart(seed: run.seed))
    }

    private func encodeWithSectionOffsets(_ run: StreamedRun) throws -> Encoded {
        try codec.encodeWithSectionOffsets(run, wands: .streamedRunStart(seed: run.seed))
    }

    private func assertDecodeThrows(_ bytes: [UInt8], _ expected: StreamedRunSaveError, _ label: String = "",
                                    line: UInt = #line) {
        XCTAssertThrowsError(try codec.decode(bytes), label, line: line) {
            XCTAssertEqual($0 as? StreamedRunSaveError, expected, label, line: line)
        }
    }

    private func little<Value: FixedWidthInteger>(_ value: Value) -> [UInt8] {
        withUnsafeBytes(of: value.littleEndian) { Array($0) }
    }
}
