import WorldTestSupport
import XCTest
@testable import SimulationCore

/// The streamed world's sanctuary rooms as generated: one per band boundary
/// on the guide corridor, the shell layout, the way through, and the pockets,
/// spawns and starts kept clear of the shell.
final class StreamedSanctuaryGenerationTests: XCTestCase {
    private typealias Generator = StreamedWorldGenerator

    /// The 0x5717_EA3D_0000_00xx family around the `StreamedRunTests` seed.
    private let pinnedSeeds: [UInt64] = (0..<5).map { 0x5717_EA3D_0000_0010 + UInt64($0) }
    /// FNV-1a 64 over the 7 room chunks of each seed in `pinnedSeeds` order, for
    /// terrain version 7. The spawn pad, pocket thresholds and blend zones reach
    /// no room chunk.
    private let expectedRoomChunkFingerprints: [UInt64] = [
        0xAFA8_4763_1D72_7B69, 0x37D0_9F45_DD42_F310, 0xC230_AD06_CC0F_37EF, 0x9CF9_356F_7579_D9CF,
        0x158C_726D_1214_7D4A,
    ]

    // MARK: - Helpers

    private func y(_ depth: Int) -> Int { -1 - depth }

    private func corridor(_ generator: Generator, depth: Int) -> Int {
        generator.corridorCenterX(atY: y(depth))
    }

    private func grown(_ rect: CellRect, by distance: Int) -> CellRect {
        CellRect(minX: rect.minX - distance, minY: rect.minY - distance,
                 maxX: rect.maxX + distance, maxY: rect.maxY + distance)
    }

    /// Empty cells between two rects along the axis that separates them most.
    private func gap(_ a: CellRect, _ b: CellRect) -> Int {
        let gapX = max(a.minX - b.maxX, b.minX - a.maxX) - 1
        let gapY = max(a.minY - b.maxY, b.minY - a.maxY) - 1
        return max(gapX, gapY)
    }

    private func cells(of rect: CellRect) -> [CellPosition] {
        (rect.minY...rect.maxY).flatMap { row in (rect.minX...rect.maxX).map { CellPosition(x: $0, y: row) } }
    }

    /// The layout of section 2 of the goal, from the room's own numbers and
    /// the corridor: side walls, ceiling and undercroft floor open on the
    /// corridor, hall floor open on the exit hole, empty otherwise.
    private func expectedMaterial(_ room: StreamedSanctuary, x: Int, depth: Int, corridorX: Int) -> Material {
        if abs(x - room.centerX) >= 73 { return .sanctuaryWall }
        switch depth - room.crossingDepth {
        case -34 ... -31, 32...35: return abs(x - corridorX) <= 12 ? .empty : .sanctuaryWall
        case 10...13: return abs(x - room.exitX) <= 6 ? .empty : .sanctuaryWall
        default: return .empty
        }
    }

    private func forEachRoom(_ body: (Generator, StreamedSanctuary) throws -> Void) rethrows {
        for seed in DailyWorld.seeds {
            let generator = Generator(seed: seed)
            for room in generator.sanctuaries {
                try body(generator, room)
            }
        }
    }

    private func label(_ generator: Generator, _ room: StreamedSanctuary) -> String {
        String(format: "seed 0x%016llx room %d", generator.seed, room.index)
    }

    // MARK: - Placement and layout

    func testRoomsAtEveryBoundary() {
        for seed in DailyWorld.seeds {
            let generator = Generator(seed: seed)
            XCTAssertEqual(generator.sanctuaries.map(\.index), Array(0..<(Generator.bandCount - 1)))
            for room in generator.sanctuaries {
                let name = label(generator, room)
                let k = room.index + 1
                let dc = room.crossingDepth
                let reach = (Generator.bandSpacing * k + 64)...(Generator.bandSpacing * k + 448)
                XCTAssertTrue(reach.contains(dc), name)
                for depth in reach.lowerBound..<dc {
                    XCTAssertEqual(generator.band(atX: corridor(generator, depth: depth), depth: depth), k - 1,
                                   "\(name): the corridor at depth \(depth) is above the boundary")
                }
                XCTAssertEqual(generator.band(atX: corridor(generator, depth: dc), depth: dc), k, name)

                let cx = corridor(generator, depth: dc)
                let cxB = corridor(generator, depth: dc + 32)
                let side = cxB >= cx ? 1 : -1
                XCTAssertEqual(room.centerX, cx, name)
                XCTAssertEqual(room.undercroftExitX, cxB, name)
                XCTAssertEqual(room.exitX, cx - 56 * side, name)
                XCTAssertEqual(generator.band(atX: cx, depth: dc - 2), k - 1, name)
                XCTAssertEqual(generator.band(atX: cx, depth: dc + 1), k, name)

                XCTAssertEqual(room.outer, CellRect(minX: cx - 76, minY: y(dc + 35), maxX: cx + 76, maxY: y(dc - 34)),
                               name)
                XCTAssertEqual(room.interior, CellRect(minX: cx - 72, minY: y(dc + 31), maxX: cx + 72,
                                                       maxY: y(dc - 30)), name)
                XCTAssertEqual(room.hallFloorTopY, y(dc + 10), name)
                XCTAssertEqual(room.undercroftFloorTopY, y(dc + 32), name)
                let outerSize = (width: room.outer.maxX - room.outer.minX + 1,
                                 height: room.outer.maxY - room.outer.minY + 1)
                let hallSize = (width: room.interior.maxX - room.interior.minX + 1,
                                height: room.interior.maxY - room.hallFloorTopY)
                XCTAssertTrue(outerSize.width <= 256 && outerSize.height <= 128, "\(name): outer \(outerSize)")
                XCTAssertTrue(hallSize.width >= 64 && hallSize.height >= 32, "\(name): hall \(hallSize)")

                let materials = generator.materials(in: room.outer)
                let width = outerSize.width
                var mismatches = 0
                for (index, material) in materials.enumerated() {
                    let x = room.outer.minX + index % width
                    let depth = -1 - (room.outer.minY + index / width)
                    let corridorX = corridor(generator, depth: depth)
                    if material != expectedMaterial(room, x: x, depth: depth, corridorX: corridorX) {
                        mismatches += 1
                    }
                }
                XCTAssertEqual(mismatches, 0, "\(name): cells off the layout")

                let cxT = corridor(generator, depth: dc - 30)
                print("SANCTUARY seed=" + String(format: "0x%016llx", seed)
                      + " k=\(k) dc=\(dc) cx=\(cx) cxT=\(cxT) exitX=\(room.exitX) undercroftExitX=\(cxB) s=\(side)")
            }
        }
    }

    /// The empty cells of the room's columns connect the corridor above it to
    /// the corridor below it. Prints, per room, the straight drop below the
    /// undercroft opening at `undercroftExitX`: rows from the undercroft
    /// floor's top to the first row where a character-wide column blocks.
    func testCorridorConnectsThroughRoom() {
        var damaging = 0
        forEachRoom { generator, room in
            let name = label(generator, room)
            let dc = room.crossingDepth
            let rect = CellRect(minX: room.outer.minX, minY: y(dc + 40), maxX: room.outer.maxX, maxY: y(dc - 40))
            let width = rect.maxX - rect.minX + 1
            let materials = generator.materials(in: rect)
            func index(_ x: Int, depth: Int) -> Int { (y(depth) - rect.minY) * width + (x - rect.minX) }
            let start = index(corridor(generator, depth: dc - 40), depth: dc - 40)
            let target = index(corridor(generator, depth: dc + 40), depth: dc + 40)
            XCTAssertEqual(materials[start], .empty, name)
            var reached = [Bool](repeating: false, count: materials.count)
            var frontier = [start]
            reached[start] = true
            while let cell = frontier.popLast() {
                let column = cell % width
                var neighbors: [Int] = []
                if column > 0 { neighbors.append(cell - 1) }
                if column < width - 1 { neighbors.append(cell + 1) }
                if cell >= width { neighbors.append(cell - width) }
                if cell + width < materials.count { neighbors.append(cell + width) }
                for next in neighbors where !reached[next] && materials[next] == .empty {
                    reached[next] = true
                    frontier.append(next)
                }
            }
            XCTAssertTrue(reached[target], "\(name): the corridor below the room is reached")

            let drop = CellRect(minX: room.undercroftExitX - 2, minY: y(dc + 32 + 2_000),
                                maxX: room.undercroftExitX + 2, maxY: y(dc + 32))
            let column = generator.materials(in: drop)
            var fall = 2_000
            for row in 0...2_000 {
                let depth = dc + 32 + row
                let base = (y(depth) - drop.minY) * 5
                if (base..<(base + 5)).contains(where: { column[$0].blocksCharacter }) {
                    fall = row
                    break
                }
            }
            let damage = PlayerVitals.fallDamage(fallDistanceCells: fall)
            if fall > PlayerVitals.safeFallCells { damaging += 1 }
            print("SANCTUARY-FALL seed=" + String(format: "0x%016llx", generator.seed)
                  + " k=\(room.index + 1) fall=\(fall) damage=\(damage) "
                  + "exceedsSafe=\(fall > PlayerVitals.safeFallCells)")
        }
        print("SANCTUARY-FALL rooms=\(DailyWorld.seeds.count * (Generator.bandCount - 1)) damaging=\(damaging)")
    }

    /// The undercroft is 18 rows high from side wall to side wall: the planned body
    /// walks it upright with 2 rows of headroom.
    func testUndercroftHasPlannedBodyClearance() {
        forEachRoom { generator, room in
            let name = label(generator, room)
            let rows = CellRect(minX: room.interior.minX, minY: room.undercroftFloorTopY + 1,
                                maxX: room.interior.maxX, maxY: room.undercroftFloorTopY + 18)
            XCTAssertEqual(PlannedBody.height + 2, 18)
            XCTAssertTrue(generator.materials(in: rows).allSatisfy { $0 == .empty }, "\(name): 18 open rows")
            let ceiling = CellRect(minX: rows.minX, minY: rows.maxY + 1, maxX: rows.maxX, maxY: rows.maxY + 1)
            let above = generator.materials(in: ceiling)
            for (index, material) in above.enumerated() where abs(rows.minX + index - room.exitX) > 6 {
                XCTAssertEqual(material, .sanctuaryWall, "\(name): the hall floor at x \(rows.minX + index)")
            }
        }
    }

    /// Both bodies get from the spawn pad through the first two rooms to 200 rows
    /// below the second, the wider one from the nearest place inside the spawn room.
    /// A body moves one cell at a time in four directions where no
    /// cell it covers blocks a character: no gravity, jump or step limit, and nothing
    /// farther than 85 columns from the corridor's center. This shows room for the
    /// body, not a played run.
    func testPlannedBodyDescendsThroughTwoBoundaries() throws {
        for seed in DailyWorld.seeds {
            let generator = Generator(seed: seed)
            let bottom = generator.sanctuaries[1].crossingDepth + 35 + 200
            let centers = (0...bottom).map { corridor(generator, depth: $0) }
            let minX = try XCTUnwrap(centers.min()) - 85, maxX = try XCTUnwrap(centers.max()) + 85
            let width = maxX - minX + 1
            let materials = generator.materials(in: CellRect(minX: minX, minY: y(bottom), maxX: maxX, maxY: y(0)))
            // Row 0 is the lowest, at depth `bottom`.
            let open = materials.enumerated().map { index, material in
                abs(minX + index % width - centers[bottom - index / width]) <= 85 && !material.blocksCharacter
            }
            let room = BodyRoom(width: width, height: bottom + 1, open: open)
            let start = try StreamedRun.startPosition(.spawnPad, generator: generator)
            let spawnRoomX = generator.corridorCenterX(atY: StreamedRun.spawnCenterRowY)
            let spawnRoom = (spawnRoomX - Generator.spawnRoomHalfWidth)...(spawnRoomX + Generator.spawnRoomHalfWidth)
            for (bodyWidth, bodyHeight) in [(PlannedBody.width, PlannedBody.height),
                                            (FixtureCharacter.width, FixtureCharacter.height)] {
                // Centered on a pad beside the spawn room's wall, the wider body would stand in it.
                let centered = start.x - (bodyWidth - FixtureCharacter.width) / 2
                let x = min(max(centered, spawnRoom.lowerBound), spawnRoom.upperBound - bodyWidth + 1)
                XCTAssertTrue(room.reachesRow(0, from: (start.y - y(bottom)) * width + x - minX,
                                              bodyWidth: bodyWidth, bodyHeight: bodyHeight),
                              "seed \(seed): a \(bodyWidth)×\(bodyHeight) body is stopped")
            }
        }
    }

    func testExitHoleClearOfOpenings() {
        forEachRoom { generator, room in
            let name = label(generator, room)
            let dc = room.crossingDepth
            let hole = (room.exitX - 6)...(room.exitX + 6)
            for depth in (dc + 32)...(dc + 35) {
                let corridorX = corridor(generator, depth: depth)
                XCTAssertFalse(hole.contains { abs($0 - corridorX) <= 12 },
                               "\(name): the undercroft opening at depth \(depth) is under the hole")
            }
            for depth in (dc - 34)...(dc - 31) {
                let corridorX = corridor(generator, depth: depth)
                for x in (corridorX - 12)...(corridorX + 12) {
                    XCTAssertGreaterThanOrEqual(abs(x - room.exitX), 9, "\(name): ceiling opening at depth \(depth)")
                }
            }
            XCTAssertLessThanOrEqual(abs(room.exitX - room.centerX) + 6, 72, name)
        }
    }

    // MARK: - Clear of the shell

    func testNoPocketNearShell() {
        let pocketMaterials = Set((0..<Generator.bandCount).flatMap { Generator.pocketMaterials(band: $0) })
        forEachRoom { generator, room in
            let rect = grown(room.outer, by: Generator.pocketClearance)
            let pockets = generator.materials(in: rect).filter { pocketMaterials.contains($0) }.count
            XCTAssertEqual(pockets, 0, "\(label(generator, room)): pocket cells within 24 of the shell")
        }
    }

    func testNoSpawnNearRoom() {
        var checkedChunks = 0
        forEachRoom { generator, room in
            let reach = grown(room.outer, by: 64)
            let low = ChunkPosition(cell: CellPosition(x: reach.minX, y: reach.minY))
            let high = ChunkPosition(cell: CellPosition(x: reach.maxX, y: reach.maxY))
            for chunkY in low.y...high.y {
                for chunkX in low.x...high.x {
                    checkedChunks += 1
                    for spawn in generator.creatureSpawns(in: ChunkPosition(x: chunkX, y: chunkY)) {
                        let kindSpecies = species(for: spawn.kind)
                        let body = CellRect(minX: spawn.cell.x, minY: spawn.cell.y,
                                            maxX: spawn.cell.x + kindSpecies.width - 1,
                                            maxY: spawn.cell.y + kindSpecies.height - 1)
                        XCTAssertGreaterThan(gap(body, room.outer), Generator.creatureSafeDistance,
                                             "\(label(generator, room)): \(spawn.kind) at \(spawn.cell)")
                    }
                }
            }
        }
        XCTAssertGreaterThan(checkedChunks, 0)
    }

    func testCorridorStartsInRoomRowsAreEmpty() throws {
        try forEachRoom { generator, room in
            let name = label(generator, room)
            let dc = room.crossingDepth
            let cxT = corridor(generator, depth: dc - 30)
            for depth in (dc - 35)...(dc + 44) {
                let position = try StreamedRun.startPosition(.corridor(depth: depth), generator: generator)
                let body = CellRect(minX: position.x, minY: position.y, maxX: position.x + FixtureCharacter.width - 1,
                                    maxY: position.y + FixtureCharacter.height - 1)
                guard (dc - 34)...(dc + 43) ~= depth else {
                    XCTAssertEqual(position, CellPosition(x: corridor(generator, depth: depth) - 2, y: y(depth)),
                                   "\(name): depth \(depth) keeps its corridor start")
                    continue
                }
                XCTAssertEqual(position, CellPosition(x: cxT - 2, y: room.hallFloorTopY + 1),
                               "\(name): depth \(depth) starts in the hall")
                XCTAssertTrue(cells(of: body).allSatisfy { generator.material(at: $0) == .empty },
                              "\(name): depth \(depth) body")
                XCTAssertTrue(cells(of: body).allSatisfy { room.interior.contains($0) }, "\(name): depth \(depth)")
                for x in body.minX...body.maxX {
                    XCTAssertEqual(generator.material(at: CellPosition(x: x, y: body.minY - 1)), .sanctuaryWall,
                                   "\(name): depth \(depth) stands on the hall floor")
                }
            }
        }
    }

    // MARK: - Pins and the rect path

    /// FNV-1a 64 over the position and materials of the chunk holding each
    /// room's crossing cell.
    func testRoomChunkFingerprints() {
        let fingerprints = pinnedSeeds.map { seed -> UInt64 in
            let generator = Generator(seed: seed)
            var hash: UInt64 = 0xcbf2_9ce4_8422_2325
            func mix(_ byte: UInt8) {
                hash ^= UInt64(byte)
                hash = hash &* 0x0000_0100_0000_01b3
            }
            func mix(_ value: Int32) {
                let bits = UInt32(bitPattern: value)
                for shift in stride(from: 0, to: 32, by: 8) {
                    mix(UInt8(truncatingIfNeeded: bits >> shift))
                }
            }
            for room in generator.sanctuaries {
                let position = ChunkPosition(cell: CellPosition(x: room.centerX, y: y(room.crossingDepth)))
                mix(Int32(position.x))
                mix(Int32(position.y))
                for material in generator.simulationChunkContent(at: position).cells {
                    mix(material.rawValue)
                }
            }
            return hash
        }
        XCTAssertEqual(fingerprints, expectedRoomChunkFingerprints,
                       "room chunks changed: bump terrainVersion and pin "
                           + fingerprints.map { String(format: "0x%016llX", $0) }.joined(separator: ", "))
    }

    /// `materials(in:)` equals `material(at:)` on each room's pocket
    /// clearance and on rects cut through the shell's corners and edges.
    func testRectPathMatchesReferenceNearRooms() {
        forEachRoom { generator, room in
            let outer = room.outer
            let rects = [
                room.pocketExclusion,
                CellRect(minX: outer.minX - 10, minY: outer.minY - 8, maxX: outer.minX + 10, maxY: outer.minY + 8),
                CellRect(minX: outer.maxX - 10, minY: outer.maxY - 8, maxX: outer.maxX + 10, maxY: outer.maxY + 8),
                CellRect(minX: outer.minX + 3, minY: outer.maxY - 2, maxX: outer.maxX - 5, maxY: outer.maxY + 30),
                CellRect(minX: room.exitX - 9, minY: room.hallFloorTopY - 5, maxX: room.exitX + 9,
                         maxY: room.hallFloorTopY + 1),
                CellRect(minX: outer.maxX - 2, minY: outer.minY - 30, maxX: outer.maxX + 1, maxY: outer.maxY + 30),
            ]
            for rect in rects {
                let width = rect.maxX - rect.minX + 1
                let materials = generator.materials(in: rect)
                let mismatches = materials.indices.filter { index in
                    let cell = CellPosition(x: rect.minX + index % width, y: rect.minY + index / width)
                    return materials[index] != generator.material(at: cell)
                }
                XCTAssertTrue(mismatches.isEmpty,
                              "\(label(generator, room)): \(mismatches.count) cells differ in \(rect)")
            }
        }
    }
}
