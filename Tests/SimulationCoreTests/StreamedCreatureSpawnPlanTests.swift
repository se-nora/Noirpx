import XCTest
@testable import SimulationCore
import WorldTestSupport

/// The streamed world's creature spawn plan is a pure function of (seed,
/// chunk): every spawn stands on a blocking floor in an empty body in the
/// generated chunk, belongs to its band's roster, keeps the safe distance from
/// every `StreamedRun.Start`, and no chunk exceeds the bound.
final class StreamedCreatureSpawnPlanTests: XCTestCase {
    private typealias Generator = StreamedWorldGenerator

    private let seed = DailyWorld.seed
    /// The seed the recorded lists and digests belong to.
    private let pinnedSeed: UInt64 = 0x5717_EA3D_0000_0001
    private let chunkSize = 64
    private let distance = StreamedWorldGenerator.creatureSafeDistance
    private let sweepChunkCount = 4_096
    /// Each band's roster straight from `CaveBiomeRoster`, independent of the
    /// plan's own table.
    private let rosters = (0..<StreamedWorldGenerator.bandCount).map {
        CaveBiomeRoster.config(forLevel: $0 + 1, height: 128).creatureRoster
    }
    /// Roster rows ("band kind") the sweep never places in the world of `pinnedSeed`.
    static let streamedRowGaps: Set<String> = [
        "b0 slimeskimmer", "b3 slimeskimmer", "b5 slimeskimmer",
        "b1 crawler",
        "b2 emberwing",
        "b4 crystalstalker", "b7 crystalstalker",
    ]

    // MARK: - Helpers

    private func chunkRect(_ chunk: ChunkPosition) -> CellRect {
        CellRect(minX: chunk.x * chunkSize, minY: chunk.y * chunkSize,
                 maxX: chunk.x * chunkSize + chunkSize - 1, maxY: chunk.y * chunkSize + chunkSize - 1)
    }

    private func body(_ spawn: StreamedCreatureSpawn) -> CellRect {
        let kindSpecies = species(for: spawn.kind)
        return CellRect(minX: spawn.cell.x, minY: spawn.cell.y,
                        maxX: spawn.cell.x + kindSpecies.width - 1, maxY: spawn.cell.y + kindSpecies.height - 1)
    }

    /// Body plus its floor row.
    private func footprint(_ spawn: StreamedCreatureSpawn) -> CellRect {
        let spawnBody = body(spawn)
        return CellRect(minX: spawnBody.minX, minY: spawnBody.minY - 1, maxX: spawnBody.maxX, maxY: spawnBody.maxY)
    }

    private func intersects(_ a: CellRect, _ b: CellRect) -> Bool {
        a.penetrationX(with: b) > 0 && a.penetrationY(with: b) > 0
    }

    private func contains(_ outer: CellRect, _ inner: CellRect) -> Bool {
        inner.minX >= outer.minX && inner.maxX <= outer.maxX && inner.minY >= outer.minY && inner.maxY <= outer.maxY
    }

    /// Chunk rows that lie entirely in `nominalDepths(band:)`, from the top.
    private func nominalChunkRows(band: Int) -> [Int] {
        let depths = Generator.nominalDepths(band: band)
        return StreamedWorld.worldChunks.y.reversed().filter { y in
            depths.contains(-1 - (y * chunkSize + chunkSize - 1)) && depths.contains(-1 - y * chunkSize)
        }
    }

    /// `sweepChunkCount` chunks of `band`'s nominal rows: every `stride`-th
    /// chunk of the rows in row-major order, `stride` odd so the columns
    /// drift from row to row.
    private func sweepChunks(band: Int) -> [ChunkPosition] {
        let rows = nominalChunkRows(band: band)
        let columns = StreamedWorld.worldChunks.x
        let total = rows.count * columns.count
        let stride = (total / sweepChunkCount - 1) | 1
        return (0..<sweepChunkCount).map { index in
            let flat = index * stride
            return ChunkPosition(x: columns.lowerBound + flat % columns.count, y: rows[flat / columns.count])
        }
    }

    private func rosterEntry(kind: Creature.Kind, band: Int) -> CreatureRosterEntry? {
        rosters[band].first { $0.kind == kind }
    }

    /// The plan's own table entry for `kind` in `band`.
    private func slot(kind: Creature.Kind, band: Int) -> CreatureRosterSlot? {
        Generator.creatureRosterTable[band].first { $0.kind == kind }
    }

    /// The roster bands a site at `cell` admits, from `bandBoundaryDepth`
    /// alone: both bands of boundary k = depth / `bandSpacing` when the cell
    /// lies -63...62 rows from it (a mixed cell), else the cell's band.
    private func admittedBands(at cell: CellPosition, generator: Generator) -> Set<Int> {
        let depth = -1 - cell.y
        let k = depth / Generator.bandSpacing
        if depth >= 0, (1..<Generator.bandCount).contains(k) {
            let offset = depth - generator.bandBoundaryDepth(k, atX: cell.x)
            if offset > -64 && offset < 63 { return [k - 1, k] }
        }
        return [generator.band(at: cell)]
    }

    /// The roster band of each of `spawns`: that of the earliest slot of
    /// `rolledKinds` after the previous spawn's slot that rolled the spawn's
    /// kind in a band its cell admits, nil when there is none.
    private func rosterBands(_ spawns: [StreamedCreatureSpawn], chunk: ChunkPosition,
                             generator: Generator) -> [Int?] {
        var remaining = rolledKinds(chunk, generator: generator)
        return spawns.map { spawn in
            let admitted = admittedBands(at: spawn.cell, generator: generator)
            guard let index = remaining.firstIndex(where: { $0.kind == spawn.kind && admitted.contains($0.band) })
            else { return nil }
            let band = remaining[index].band
            remaining.removeFirst(index + 1)
            return band
        }
    }

    /// Checks the bound, and for every spawn: inside the chunk, empty body and
    /// blocking floor in `simulationChunkContent(at:)`, from a slot whose
    /// roster band its cell admits (`rosterBands`), kind in that band's roster
    /// with every rule holding on `material(at:)`, and no overlap with an
    /// earlier spawn's body and floor.
    private func assertValid(_ spawns: [StreamedCreatureSpawn], chunk: ChunkPosition, generator: Generator,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertLessThanOrEqual(spawns.count, Generator.maxCreatureSpawnsPerChunk, "chunk \(chunk)",
                                 file: file, line: line)
        guard !spawns.isEmpty else { return }
        let rect = chunkRect(chunk)
        let bands = rosterBands(spawns, chunk: chunk, generator: generator)
        let content = generator.simulationChunkContent(at: chunk).cells
        func material(_ x: Int, _ y: Int) -> Material {
            content[(y - rect.minY) * chunkSize + (x - rect.minX)]
        }
        for (index, spawn) in spawns.enumerated() {
            let spawnFootprint = footprint(spawn)
            guard contains(rect, spawnFootprint) else {
                XCTFail("chunk \(chunk): \(spawn) body or floor outside the chunk", file: file, line: line)
                continue
            }
            let spawnBody = body(spawn)
            let floorBlocks = (spawnBody.minX...spawnBody.maxX).allSatisfy {
                material($0, spawnBody.minY - 1).blocksCharacter
            }
            let bodyEmpty = (spawnBody.minY...spawnBody.maxY).allSatisfy { y in
                (spawnBody.minX...spawnBody.maxX).allSatisfy { material($0, y) == .empty }
            }
            XCTAssertTrue(floorBlocks, "chunk \(chunk): \(spawn) floor does not block", file: file, line: line)
            XCTAssertTrue(bodyEmpty, "chunk \(chunk): \(spawn) body not empty", file: file, line: line)
            guard let band = bands[index] else {
                XCTFail("chunk \(chunk): \(spawn) from no slot whose roster band its cell admits", file: file, line: line)
                continue
            }
            if let entry = rosterEntry(kind: spawn.kind, band: band) {
                let holds = satisfiesRules(entry.spawnRules, pos: spawn.cell, species: species(for: spawn.kind)) {
                    generator.material(at: CellPosition(x: $0, y: $1))
                }
                XCTAssertTrue(holds, "chunk \(chunk): \(spawn) breaks \(entry.spawnRules)", file: file, line: line)
            } else {
                XCTFail("chunk \(chunk): \(spawn.kind) not in band \(band)'s roster", file: file, line: line)
            }
            for earlier in spawns[..<index] {
                XCTAssertFalse(intersects(footprint(earlier), spawnFootprint), "chunk \(chunk): \(earlier) overlaps \(spawn)",
                               file: file, line: line)
            }
        }
    }

    /// The first draw of slot `slotIndex` of `chunk` and the anchor cell its
    /// bits 0...11 pick.
    private func anchor(_ chunk: ChunkPosition, slot slotIndex: Int,
                        generator: Generator) -> (draw: UInt64, cell: CellPosition) {
        var random = SplitMix64(seed: Generator.creatureSlotSeed(seed: generator.seed, chunk: chunk, slot: slotIndex))
        let anchorDraw = random.next()
        return (anchorDraw, CellPosition(x: chunk.x * chunkSize + Int(anchorDraw & 63),
                                         y: chunk.y * chunkSize + Int((anchorDraw >> 6) & 63)))
    }

    /// The roster band of slot `slotIndex` of `chunk`.
    private func rosterBand(_ chunk: ChunkPosition, slot slotIndex: Int, generator: Generator) -> Int {
        let slotAnchor = anchor(chunk, slot: slotIndex, generator: generator)
        return Generator.creatureRosterBand(blend: generator.bandBlend(atX: slotAnchor.cell.x,
                                                                       depth: -1 - slotAnchor.cell.y),
                                            anchorDraw: slotAnchor.draw)
    }

    /// The kinds the slots of `chunk` roll before any terrain is read, with
    /// each slot's roster band.
    private func rolledKinds(_ chunk: ChunkPosition, generator: Generator) -> [(kind: Creature.Kind, band: Int)] {
        (0..<Generator.maxCreatureSpawnsPerChunk).compactMap { (slotIndex: Int) -> (kind: Creature.Kind, band: Int)? in
            var random = SplitMix64(seed: Generator.creatureSlotSeed(seed: generator.seed, chunk: chunk, slot: slotIndex))
            _ = random.next()
            let band = rosterBand(chunk, slot: slotIndex, generator: generator)
            let roll = Int(random.next() >> 48)
            var cumulative = 0
            for entry in Generator.creatureRosterTable[band] {
                cumulative += entry.weight
                if roll < cumulative { return (entry.kind, band) }
            }
            return nil
        }
    }

    // MARK: - Exclusion oracle

    private func startBody(_ cell: CellPosition) -> CellRect {
        CellRect(minX: cell.x, minY: cell.y, maxX: cell.x + FixtureCharacter.width - 1,
                 maxY: cell.y + FixtureCharacter.height - 1)
    }

    /// Empty cells between two rects along the axis that separates them most.
    private func oracleGap(_ a: CellRect, _ b: CellRect) -> Int {
        let gapX = max(a.minX - b.maxX, b.minX - a.maxX) - 1
        let gapY = max(a.minY - b.maxY, b.minY - a.maxY) - 1
        return max(gapX, gapY)
    }

    /// Every start a body in `chunk` may come near: the pad, all 8 galleries,
    /// and the corridor body at every corridor start row within 128 rows of
    /// the chunk. A corridor start that moves into a sanctuary room lies
    /// inside the room's `outer` (`testCorridorStartsInRoomRowsAreEmpty`),
    /// which the room clearance keeps spawns from, so its corridor body
    /// stands in for it.
    private func oracleStarts(_ chunk: ChunkPosition, generator: Generator) throws -> [CellRect] {
        var starts = [startBody(try StreamedRun.startPosition(.spawnPad, generator: generator))]
        for band in 0..<Generator.bandCount {
            starts.append(startBody(try StreamedRun.startPosition(.gallery(band: band), generator: generator)))
        }
        let rect = chunkRect(chunk)
        let shallowest = max(StreamedRun.corridorStartDepths.lowerBound, -1 - (rect.maxY + 128))
        let deepest = min(StreamedRun.corridorStartDepths.upperBound, -1 - (rect.minY - 128))
        if shallowest <= deepest {
            for depth in shallowest...deepest {
                let y = -1 - depth
                let centerX = generator.corridorCenterX(atY: y + FixtureCharacter.height / 2)
                starts.append(startBody(CellPosition(x: centerX - FixtureCharacter.width / 2, y: y)))
            }
        }
        return starts
    }

    private func oracleExcludes(_ body: CellRect, starts: [CellRect]) -> Bool {
        starts.contains { oracleGap(body, $0) <= distance }
    }

    private static let bodySizes = [(width: 2, height: 2), (width: 5, height: 4)]

    /// Compares `StartExclusion.excludes` with the oracle for every body
    /// position of both sizes in `chunk`; returns the oracle's excluded and
    /// allowed counts.
    @discardableResult
    private func assertExclusionMatchesOracle(_ chunk: ChunkPosition, generator: Generator,
                                              file: StaticString = #filePath,
                                              line: UInt = #line) throws -> (excluded: Int, allowed: Int) {
        let exclusion = StartExclusion(generator: generator, chunk: chunk)
        let starts = try oracleStarts(chunk, generator: generator)
        let rect = chunkRect(chunk)
        var excluded = 0
        var allowed = 0
        var mismatches = 0
        var firstMismatch: CellRect?
        for size in Self.bodySizes {
            for y in (rect.minY + 1)...(rect.maxY - size.height + 1) {
                for x in rect.minX...(rect.maxX - size.width + 1) {
                    let body = CellRect(minX: x, minY: y, maxX: x + size.width - 1, maxY: y + size.height - 1)
                    let expected = oracleExcludes(body, starts: starts)
                    if exclusion.excludes(body) != expected {
                        mismatches += 1
                        if firstMismatch == nil { firstMismatch = body }
                    }
                    if expected { excluded += 1 } else { allowed += 1 }
                }
            }
        }
        XCTAssertEqual(mismatches, 0, "chunk \(chunk): first mismatch \(String(describing: firstMismatch))",
                       file: file, line: line)
        return (excluded, allowed)
    }

    private func block(around center: ChunkPosition) -> [ChunkPosition] {
        var chunks: [ChunkPosition] = []
        for dy in -1...1 {
            for dx in -1...1 {
                let chunk = ChunkPosition(x: center.x + dx, y: center.y + dy)
                if StreamedWorld.worldChunks.contains(chunk) { chunks.append(chunk) }
            }
        }
        return chunks
    }

    /// Asserts the oracle agreement over the 3 × 3 block around `center` and
    /// that the block holds both excluded and allowed bodies.
    private func assertBlockMatchesOracle(around center: ChunkPosition, name: String, generator: Generator,
                                          file: StaticString = #filePath, line: UInt = #line) throws {
        var excluded = 0
        var allowed = 0
        for chunk in block(around: center) {
            let counts = try assertExclusionMatchesOracle(chunk, generator: generator, file: file, line: line)
            excluded += counts.excluded
            allowed += counts.allowed
        }
        XCTAssertGreaterThan(excluded, 0, "\(name): no excluded body", file: file, line: line)
        XCTAssertGreaterThan(allowed, 0, "\(name): no allowed body", file: file, line: line)
    }

    private func corridorChunk(atDepth depth: Int, generator: Generator) -> ChunkPosition {
        let y = -1 - depth
        return ChunkPosition(cell: CellPosition(x: generator.corridorCenterX(atY: y), y: y))
    }

    // MARK: - Sweep

    /// 4,096 chunks per band inside its nominal depths: every rule holds, each
    /// band places at least four species of four footprints, and the measured
    /// density per band is printed next to the roster target W_b / 128.
    func testSweepHoldsEveryRuleInEveryBandAndPrintsDensity() {
        sweep(seed: seed)
    }

    /// The roster rows that stay empty depend on the world, so the documented
    /// list belongs to one seed.
    func testPinnedSweepLeavesOnlyTheListedRosterRowsEmpty() {
        XCTAssertEqual(sweep(seed: pinnedSeed), Self.streamedRowGaps)
    }

    /// Returns the roster rows ("band kind") without a spawn.
    @discardableResult
    private func sweep(seed: UInt64) -> Set<String> {
        let generator = Generator(seed: seed)
        var twoSpawnChunks = 0
        var rowGaps: Set<String> = []
        var report = ["band chunks spawns measured target measured/target kinds(placed/rolled)"]
        for band in 0..<Generator.bandCount {
            let chunks = sweepChunks(band: band)
            var spawnCount = 0
            var placed: [Creature.Kind: Int] = [:]
            var rolled: [Creature.Kind: Int] = [:]
            for chunk in chunks {
                let spawns = generator.creatureSpawns(in: chunk)
                assertValid(spawns, chunk: chunk, generator: generator)
                spawnCount += spawns.count
                if spawns.count == 2 { twoSpawnChunks += 1 }
                for spawn in spawns { placed[spawn.kind, default: 0] += 1 }
                for roll in rolledKinds(chunk, generator: generator) { rolled[roll.kind, default: 0] += 1 }
            }
            XCTAssertGreaterThan(spawnCount, 0, "band \(band): no spawn in \(chunks.count) chunks")
            let footprints = Set(placed.keys.map { "\(species(for: $0).width)x\(species(for: $0).height)" })
            XCTAssertGreaterThanOrEqual(placed.count, 4, "band \(band) species")
            XCTAssertGreaterThanOrEqual(footprints.count, 4, "band \(band) footprints")
            print("band \(band): \(placed.count) species, footprints \(footprints.sorted())")
            rowGaps.formUnion(rosters[band].filter { placed[$0.kind] == nil }.map { "b\(band) \($0.kind)" })
            let target = rosters[band].reduce(0.0) { $0 + Double($1.countBudget) * $1.depthScaling } / 128
            let measured = Double(spawnCount) / Double(chunks.count)
            let kinds = rosters[band].map { "\($0.kind.rawValue) \(placed[$0.kind] ?? 0)/\(rolled[$0.kind] ?? 0)" }
            report.append("\(band) \(chunks.count) \(spawnCount) \(String(format: "%.4f", measured)) "
                          + "\(String(format: "%.4f", target)) \(String(format: "%.2f", measured / target)) "
                          + kinds.joined(separator: ", "))
        }
        report.append("two-spawn chunks: \(twoSpawnChunks)")
        print("StreamedCreatureSpawnPlan sweep (seed \(String(seed, radix: 16)))\n" + report.joined(separator: "\n"))
        return rowGaps
    }

    /// Spitling is placed from band 2, burstback from band 3 and turretmoth
    /// from band 4, never before, over the sweep chunks whose plan windows
    /// hold no mixed cell (a mixed cell may draw the deeper band's roster).
    func testRangedKindsPlaceOnlyFromTheirIntroductionBand() {
        let generator = Generator(seed: seed)
        let introductionBands: [Creature.Kind: Int] = [.spitling: 2, .burstback: 3, .turretmoth: 4]
        var placedBands: [Creature.Kind: Set<Int>] = [:]
        for band in 0..<Generator.bandCount {
            for chunk in sweepChunks(band: band) where !windowHoldsMixedCell(chunk, generator: generator) {
                for spawn in generator.creatureSpawns(in: chunk) where introductionBands[spawn.kind] != nil {
                    placedBands[spawn.kind, default: []].insert(band)
                }
            }
        }
        for (kind, introduction) in introductionBands {
            let bands = placedBands[kind] ?? []
            XCTAssertFalse(bands.isEmpty, "\(kind) is never placed")
            XCTAssertTrue(bands.allSatisfy { $0 >= introduction },
                          "\(kind) placed in bands \(bands.sorted()) before its introduction band \(introduction)")
        }
    }

    // MARK: - Determinism

    /// The first 64 non-empty sweep chunks give the same list on a repeated
    /// call, in a shuffled order on a fresh generator, and after their 8
    /// neighbors.
    func testSameListOnRepeatShuffledAndAfterNeighbors() {
        let generator = Generator(seed: seed)
        var chunks: [ChunkPosition] = []
        var expected: [[StreamedCreatureSpawn]] = []
        sweep: for band in 0..<Generator.bandCount {
            for chunk in sweepChunks(band: band) {
                let spawns = generator.creatureSpawns(in: chunk)
                guard !spawns.isEmpty else { continue }
                chunks.append(chunk)
                expected.append(spawns)
                if chunks.count == 64 { break sweep }
            }
        }
        XCTAssertEqual(chunks.count, 64)
        for (chunk, spawns) in zip(chunks, expected) {
            XCTAssertEqual(generator.creatureSpawns(in: chunk), spawns, "repeat changed chunk \(chunk)")
        }
        var shuffler = DeterministicShuffler(seed: 0xC2EA_7E5)
        var order = Array(chunks.indices)
        order.shuffle(using: &shuffler)
        let shuffledGenerator = Generator(seed: seed)
        for index in order {
            XCTAssertEqual(shuffledGenerator.creatureSpawns(in: chunks[index]), expected[index],
                           "shuffled order changed chunk \(chunks[index])")
        }
        for (chunk, spawns) in zip(chunks, expected) {
            let fresh = Generator(seed: seed)
            for dy in -1...1 {
                for dx in -1...1 where !(dx == 0 && dy == 0) {
                    _ = fresh.creatureSpawns(in: ChunkPosition(x: chunk.x + dx, y: chunk.y + dy))
                }
            }
            XCTAssertEqual(fresh.creatureSpawns(in: chunk), spawns, "neighbors changed chunk \(chunk)")
        }
    }

    /// 64 chunks of every band give equal plans from a second generator that
    /// is queried in reverse order.
    func testPlansMatchAcrossGeneratorsAndQueryOrder() {
        let chunks = (0..<Generator.bandCount).flatMap { sweepChunks(band: $0).prefix(64) }
        let first = Generator(seed: seed)
        let second = Generator(seed: seed)
        let forward = chunks.map { first.creatureSpawns(in: $0) }
        let reversed: [[StreamedCreatureSpawn]] = chunks.reversed().map { second.creatureSpawns(in: $0) }
        XCTAssertEqual(forward, Array(reversed.reversed()))
        XCTAssertFalse(forward.allSatisfy(\.isEmpty))
    }

    /// The pre-generation workers' one-pass content and plan equal the
    /// separate ones, for chunks with and without spawns, the world's
    /// corners and a chunk outside the world.
    func testContentAndPlanFromOneGenerationEqualTheSeparateOnes() {
        let generator = Generator(seed: seed)
        let worldChunks = StreamedWorld.worldChunks
        var chunks = [
            ChunkPosition(x: worldChunks.x.lowerBound, y: worldChunks.y.upperBound),
            ChunkPosition(x: worldChunks.x.upperBound, y: worldChunks.y.upperBound),
            ChunkPosition(x: worldChunks.x.lowerBound, y: worldChunks.y.lowerBound),
            ChunkPosition(x: worldChunks.x.upperBound, y: worldChunks.y.lowerBound),
            ChunkPosition(x: worldChunks.x.upperBound + 1, y: worldChunks.y.upperBound),
        ]
        for band in 0..<Generator.bandCount {
            chunks.append(contentsOf: sweepChunks(band: band).prefix(32))
        }
        var withSpawns = 0
        for chunk in chunks {
            let combined = generator.simulationChunkContentAndCreatureSpawns(at: chunk)
            let spawns = generator.creatureSpawns(in: chunk)
            XCTAssertEqual(combined.content, generator.simulationChunkContent(at: chunk), "content of chunk \(chunk)")
            XCTAssertEqual(combined.creatureSpawns, spawns, "plan of chunk \(chunk)")
            if !spawns.isEmpty { withSpawns += 1 }
        }
        XCTAssertGreaterThan(withSpawns, 0)
        XCTAssertLessThan(withSpawns, chunks.count)
    }

    /// Over the first 1,024 band-0 sweep chunks both seeds spawn and their
    /// lists differ in at least one chunk.
    func testDifferentSeedsGiveDifferentLists() {
        let chunks = sweepChunks(band: 0).prefix(1_024)
        let first = Generator(seed: seed)
        let second = Generator(seed: DailyWorld.seeds[1])
        var firstSpawns = 0
        var secondSpawns = 0
        var differing = 0
        for chunk in chunks {
            let firstList = first.creatureSpawns(in: chunk)
            let secondList = second.creatureSpawns(in: chunk)
            firstSpawns += firstList.count
            secondSpawns += secondList.count
            if firstList != secondList { differing += 1 }
        }
        XCTAssertGreaterThan(firstSpawns, 0)
        XCTAssertGreaterThan(secondSpawns, 0)
        XCTAssertGreaterThan(differing, 0)
    }

    // MARK: - Pinned lists

    /// Exact lists for five chunks of `pinnedSeed`, recorded from the plan as
    /// implemented; any change to the hash, draws, roster table, site rules
    /// or exclusion moves at least one of them.
    func testPinnedChunksKeepTheirExactLists() {
        let generator = Generator(seed: pinnedSeed)
        let pinned: [(chunk: ChunkPosition, spawns: [StreamedCreatureSpawn])] = [
            // First single-spawn chunk of `sweepChunks(band: 0)`.
            (ChunkPosition(x: 222, y: -2),
             [StreamedCreatureSpawn(kind: .scuttler, cell: CellPosition(x: 14_210, y: -108))]),
            // First single-spawn chunk of `sweepChunks(band: 3)`.
            (ChunkPosition(x: 117, y: -200),
             [StreamedCreatureSpawn(kind: .scuttler, cell: CellPosition(x: 7_526, y: -12_785))]),
            // First single-spawn chunk of `sweepChunks(band: 6)`.
            (ChunkPosition(x: 0, y: -392),
             [StreamedCreatureSpawn(kind: .basher, cell: CellPosition(x: 12, y: -25_082))]),
            // `twoSpawnChunk(generator:)`: the first two-spawn chunk.
            (ChunkPosition(x: 29, y: -8),
             [StreamedCreatureSpawn(kind: .bounder, cell: CellPosition(x: 1_877, y: -497)),
              StreamedCreatureSpawn(kind: .crawler, cell: CellPosition(x: 1_910, y: -451))]),
            // First non-empty chunk of `straddlingChunks(k: 1)` whose top and
            // bottom rows lie in different bands at its left or right column.
            (ChunkPosition(x: 117, y: -67),
             [StreamedCreatureSpawn(kind: .scuttler, cell: CellPosition(x: 7_492, y: -4_235))]),
        ]
        for (chunk, spawns) in pinned {
            XCTAssertEqual(generator.creatureSpawns(in: chunk), spawns, "chunk \(chunk)")
        }
        let straddling = pinned[4].chunk
        let columns = [straddling.x * chunkSize, straddling.x * chunkSize + chunkSize - 1]
        XCTAssertTrue(columns.contains {
            generator.band(at: CellPosition(x: $0, y: straddling.y * chunkSize))
                != generator.band(at: CellPosition(x: $0, y: straddling.y * chunkSize + chunkSize - 1))
        }, "chunk \(straddling) does not straddle a band boundary")
    }

    // MARK: - Exclusion

    /// The pad, every gallery and the corridor at two rows of every band:
    /// `StartExclusion` equals the brute-force oracle at every body position
    /// of the smallest (2 × 2) and largest (5 × 4) rostered body.
    func testStartExclusionMatchesOracleAroundEveryStart() throws {
        let generator = Generator(seed: seed)
        let pad = try StreamedRun.startPosition(.spawnPad, generator: generator)
        try assertBlockMatchesOracle(around: ChunkPosition(cell: pad), name: "pad", generator: generator)
        for band in 0..<Generator.bandCount {
            let gallery = try StreamedRun.startPosition(.gallery(band: band), generator: generator)
            try assertBlockMatchesOracle(around: ChunkPosition(cell: gallery), name: "gallery \(band)",
                                         generator: generator)
        }
        for band in 0..<Generator.bandCount {
            let depths = Generator.nominalDepths(band: band)
            let middle = (depths.lowerBound + depths.upperBound) / 2
            try assertBlockMatchesOracle(around: corridorChunk(atDepth: middle, generator: generator),
                                         name: "corridor band \(band) middle", generator: generator)
            try assertBlockMatchesOracle(around: corridorChunk(atDepth: depths.lowerBound, generator: generator),
                                         name: "corridor band \(band) first row", generator: generator)
        }
    }

    /// Above the shallowest corridor start (row -81) and below the deepest
    /// (row -32,001) no corridor row is in range: the top chunk gives nil for
    /// bodies from row -14 up (the shallowest start row plus the character
    /// height plus the safe distance) and still agrees with the oracle (the
    /// pad may exclude); the bottom chunk gives nil everywhere and excludes
    /// nothing.
    func testRowsWithoutCorridorStartsGiveNoCorridorRange() throws {
        let generator = Generator(seed: seed)
        let top = ChunkPosition(x: generator.corridorCenterX(atY: -32) / chunkSize, y: -1)
        let topExclusion = StartExclusion(generator: generator, chunk: top)
        // Shallowest start row -81 (depth 80), plus the character height and
        // the safe distance 50 (D).
        let lastRowWithRange = -81 + FixtureCharacter.height + 50
        for size in Self.bodySizes {
            for y in (chunkRect(top).minY + 1)...(chunkRect(top).maxY - size.height + 1) {
                let range = topExclusion.corridorCenterRange(bodyMinY: y, height: size.height)
                XCTAssertEqual(range == nil, y > lastRowWithRange,
                               "row \(y) height \(size.height): \(String(describing: range))")
            }
        }
        try assertExclusionMatchesOracle(top, generator: generator)

        let bottom = ChunkPosition(x: generator.corridorCenterX(atY: -32_740) / chunkSize, y: -512)
        let bottomExclusion = StartExclusion(generator: generator, chunk: bottom)
        let rect = chunkRect(bottom)
        for size in Self.bodySizes {
            for y in (rect.minY + 1)...(rect.maxY - size.height + 1) {
                XCTAssertNil(bottomExclusion.corridorCenterRange(bodyMinY: y, height: size.height), "row \(y)")
                for x in rect.minX...(rect.maxX - size.width + 1) {
                    let body = CellRect(minX: x, minY: y, maxX: x + size.width - 1, maxY: y + size.height - 1)
                    XCTAssertFalse(bottomExclusion.excludes(body), "body \(body)")
                }
            }
        }
        let counts = try assertExclusionMatchesOracle(bottom, generator: generator)
        XCTAssertEqual(counts.excluded, 0)
    }

    /// A gap of exactly D cells is excluded and D + 1 allowed, beside a
    /// gallery start and below the deepest corridor start.
    func testSafeDistanceBoundary() throws {
        let generator = Generator(seed: seed)
        XCTAssertEqual(StartExclusion.gap(CellRect(minX: 0, minY: 0, maxX: 1, maxY: 1),
                                          CellRect(minX: 2, minY: 0, maxX: 3, maxY: 1)), 0)
        XCTAssertEqual(StartExclusion.gap(CellRect(minX: 0, minY: 0, maxX: 1, maxY: 1),
                                          CellRect(minX: 1, minY: 1, maxX: 3, maxY: 3)), -1)

        // Gallery 2: a 2 × 2 body to the right of the start, on the start's
        // rows (moved one row down when that row is a chunk's top row).
        let gallery = startBody(try StreamedRun.startPosition(.gallery(band: 2), generator: generator))
        let galleryRow = gallery.minY & (chunkSize - 1) == chunkSize - 1 ? gallery.minY - 1 : gallery.minY
        for (gap, excluded) in [(distance, true), (distance + 1, false)] {
            let x = gallery.maxX + gap + 1
            let body = CellRect(minX: x, minY: galleryRow, maxX: x + 1, maxY: galleryRow + 1)
            XCTAssertEqual(oracleGap(body, gallery), gap)
            let chunk = ChunkPosition(cell: CellPosition(x: body.minX, y: body.minY))
            XCTAssertTrue(contains(chunkRect(chunk), body), "gallery body \(body) leaves chunk \(chunk)")
            XCTAssertEqual(StartExclusion(generator: generator, chunk: chunk).excludes(body), excluded,
                           "gallery gap \(gap)")
            XCTAssertEqual(oracleExcludes(body, starts: try oracleStarts(chunk, generator: generator)), excluded)
        }

        // Depth 32,000 (row -32,001): a 2 × 2 body straight below the start;
        // no start row lies below it, so the vertical gap decides.
        let deepest = startBody(try StreamedRun.startPosition(
            .corridor(depth: StreamedRun.corridorStartDepths.upperBound), generator: generator))
        for (gap, excluded) in [(distance, true), (distance + 1, false)] {
            let maxY = deepest.minY - gap - 1
            let body = CellRect(minX: deepest.minX, minY: maxY - 1, maxX: deepest.minX + 1, maxY: maxY)
            XCTAssertEqual(oracleGap(body, deepest), gap)
            let chunk = ChunkPosition(cell: CellPosition(x: body.minX, y: body.minY))
            XCTAssertTrue(contains(chunkRect(chunk), body), "corridor body \(body) leaves chunk \(chunk)")
            XCTAssertEqual(StartExclusion(generator: generator, chunk: chunk).excludes(body), excluded,
                           "corridor gap \(gap)")
            XCTAssertEqual(oracleExcludes(body, starts: try oracleStarts(chunk, generator: generator)), excluded)
        }
    }

    /// Every spawn of the corridor chunks of every band (7 columns around the
    /// corridor) and of the 9 × 9 blocks around the pad and each gallery start
    /// keeps the safe distance from every start, and both sets keep spawns.
    func testNoSpawnWithinSafeDistanceOfAnyStart() throws {
        let generator = Generator(seed: seed)
        func survivors(in chunks: [ChunkPosition]) throws -> Int {
            var count = 0
            for chunk in chunks {
                let spawns = generator.creatureSpawns(in: chunk)
                guard !spawns.isEmpty else { continue }
                let starts = try oracleStarts(chunk, generator: generator)
                for spawn in spawns {
                    XCTAssertFalse(oracleExcludes(body(spawn), starts: starts), "chunk \(chunk): \(spawn)")
                }
                count += spawns.count
            }
            return count
        }
        var corridorChunks: [ChunkPosition] = []
        for band in 0..<Generator.bandCount {
            for row in nominalChunkRows(band: band) {
                let centerY = row * chunkSize + chunkSize / 2
                let column = generator.corridorCenterX(atY: centerY) / chunkSize
                for x in (column - 3)...(column + 3) {
                    corridorChunks.append(ChunkPosition(x: x, y: row))
                }
            }
        }
        var startChunks: [ChunkPosition] = []
        var centers = [try StreamedRun.startPosition(.spawnPad, generator: generator)]
        for band in 0..<Generator.bandCount {
            centers.append(try StreamedRun.startPosition(.gallery(band: band), generator: generator))
        }
        for center in centers.map({ ChunkPosition(cell: $0) }) {
            for dy in -4...4 {
                for dx in -4...4 {
                    let chunk = ChunkPosition(x: center.x + dx, y: center.y + dy)
                    if StreamedWorld.worldChunks.contains(chunk) { startChunks.append(chunk) }
                }
            }
        }
        let corridorSurvivors = try survivors(in: corridorChunks)
        let startSurvivors = try survivors(in: startChunks)
        print("StreamedCreatureSpawnPlan exclusion: corridor chunks \(corridorChunks.count) spawns "
              + "\(corridorSurvivors); pad and gallery chunks \(startChunks.count) spawns \(startSurvivors)")
        XCTAssertGreaterThan(corridorSurvivors, 0)
        XCTAssertGreaterThan(startSurvivors, 0)
    }

    // MARK: - Band boundaries

    /// Chunks whose depth range meets boundary k's wobble zone (depth
    /// 4,096k + 64...4,096k + 448), all 256 columns.
    private func straddlingChunks(k: Int) -> [ChunkPosition] {
        let zone = (Generator.bandSpacing * k + 64)...(Generator.bandSpacing * k + 448)
        var chunks: [ChunkPosition] = []
        for y in StreamedWorld.worldChunks.y.reversed() {
            let depths = (-1 - (y * chunkSize + chunkSize - 1))...(-1 - y * chunkSize)
            guard depths.overlaps(zone) else { continue }
            for x in StreamedWorld.worldChunks.x {
                chunks.append(ChunkPosition(x: x, y: y))
            }
        }
        return chunks
    }

    /// Across every band boundary each slot's kind is in its roster band's
    /// roster, each spawn comes from a slot whose roster band its cell admits
    /// (`assertValid`), both bands keep spawns, and some spawns stand on a
    /// cell of the other band, which only a mixed cell allows.
    func testChunksAcrossBandBoundariesUseAdmittedRosters() {
        let generator = Generator(seed: seed)
        var crossing = 0
        for k in 1..<Generator.bandCount {
            var bandsSeen = Set<Int>()
            for chunk in straddlingChunks(k: k) {
                for roll in rolledKinds(chunk, generator: generator) {
                    XCTAssertTrue([k - 1, k].contains(roll.band), "boundary \(k) chunk \(chunk): band \(roll.band)")
                    XCTAssertNotNil(rosterEntry(kind: roll.kind, band: roll.band),
                                    "chunk \(chunk): \(roll.kind) not in band \(roll.band)'s roster")
                }
                let spawns = generator.creatureSpawns(in: chunk)
                assertValid(spawns, chunk: chunk, generator: generator)
                for (spawn, band) in zip(spawns, rosterBands(spawns, chunk: chunk, generator: generator)) {
                    guard let band else { continue }
                    bandsSeen.insert(band)
                    if band != generator.band(at: spawn.cell) {
                        XCTAssertEqual(admittedBands(at: spawn.cell, generator: generator), [k - 1, k])
                        crossing += 1
                    }
                }
            }
            XCTAssertTrue(bandsSeen.contains(k - 1), "boundary \(k): no spawn of band \(k - 1)")
            XCTAssertTrue(bandsSeen.contains(k), "boundary \(k): no spawn of band \(k)")
        }
        XCTAssertGreaterThan(crossing, 0, "no spawn on a mixed cell of the other band")
        print("StreamedCreatureSpawnPlan boundary spawns on the other band's mixed cells: \(crossing)")
    }

    /// A mixed cell lets a roster reach rows where every column lies in the
    /// other band: seed 1's deeper band-4 roster in a chunk wholly inside
    /// `nominalDepths(band: 3)`, and seed 13's shallower band-5 roster in a
    /// chunk at rows 448...511 of boundary 6's generation-chunk row, wholly
    /// inside `nominalDepths(band: 6)`. Each spawn stands on a mixed cell of
    /// the other band, and every cell of the chunk admits the nominal band,
    /// whose roster so skips the admission check there.
    func testRostersReachMixedCellsInsideTheOtherBandsNominalRows() {
        let cases: [(seed: UInt64, chunk: ChunkPosition, band: Int, nominalBand: Int, spawn: StreamedCreatureSpawn)] = [
            (1, ChunkPosition(x: 221, y: -257), 4, 3,
             StreamedCreatureSpawn(kind: .crawler, cell: CellPosition(x: 14_173, y: -16_428))),
            (13, ChunkPosition(x: 217, y: -392), 5, 6,
             StreamedCreatureSpawn(kind: .scuttler, cell: CellPosition(x: 13_937, y: -25_030))),
        ]
        for found in cases {
            let generator = Generator(seed: found.seed)
            let rect = chunkRect(found.chunk)
            let nominal = Generator.nominalDepths(band: found.nominalBand)
            XCTAssertTrue(nominal.contains(-1 - rect.maxY) && nominal.contains(-1 - rect.minY), "chunk \(found.chunk)")
            let spawns = generator.creatureSpawns(in: found.chunk)
            assertValid(spawns, chunk: found.chunk, generator: generator)
            guard let index = spawns.firstIndex(of: found.spawn) else {
                XCTFail("seed \(found.seed) chunk \(found.chunk): \(spawns)")
                continue
            }
            XCTAssertEqual(rosterBands(spawns, chunk: found.chunk, generator: generator)[index], found.band)
            XCTAssertEqual(generator.band(at: found.spawn.cell), found.nominalBand)
            XCTAssertEqual(admittedBands(at: found.spawn.cell, generator: generator), [found.band, found.nominalBand])
            for y in rect.minY...rect.maxY {
                for x in rect.minX...rect.maxX
                where !generator.creatureSiteAdmits(band: found.nominalBand, at: CellPosition(x: x, y: y)) {
                    return XCTFail("seed \(found.seed): (\(x), \(y)) does not admit band \(found.nominalBand)")
                }
            }
        }
    }

    /// Per seed, `creatureSiteAdmits(band:at:)` agrees with `admittedBands`
    /// for every band at every cell of 16 columns over each boundary's
    /// generation-chunk row (depth 4,096k ... 4,096k + 511). Every chunk at
    /// that row's first or last 64 rows (wholly inside `nominalDepths` of
    /// band k - 1 or k) whose window holds a mixed cell admits that band at
    /// every cell, and such chunks hold mixed cells at both rows.
    func testSiteAdmissionFollowsTheBlend() {
        for planSeed in DailyWorld.seeds {
            let generator = Generator(seed: planSeed)
            for k in 1..<Generator.bandCount {
                for x in stride(from: 0, to: Generator.worldWidth, by: 1_031) {
                    for depth in (Generator.bandSpacing * k)..<(Generator.bandSpacing * k + 512) {
                        let cell = CellPosition(x: x, y: -1 - depth)
                        let admitted = admittedBands(at: cell, generator: generator)
                        for band in 0..<Generator.bandCount
                        where generator.creatureSiteAdmits(band: band, at: cell) != admitted.contains(band) {
                            return XCTFail("seed \(planSeed): \(cell) band \(band), admitted \(admitted)")
                        }
                    }
                }
            }
            for (rowOffset, bandOffset) in [(0, -1), (7, 0)] {
                var mixedCells = 0
                for k in 1..<Generator.bandCount {
                    let nominalBand = k + bandOffset
                    for chunkX in StreamedWorld.worldChunks.x {
                        let chunk = ChunkPosition(x: chunkX, y: -1 - (64 * k + rowOffset))
                        let rect = chunkRect(chunk)
                        let nominal = Generator.nominalDepths(band: nominalBand)
                        XCTAssertTrue(nominal.contains(-1 - rect.maxY) && nominal.contains(-1 - rect.minY))
                        guard windowHoldsMixedCell(chunk, generator: generator) else { continue }
                        for y in rect.minY...rect.maxY {
                            for x in rect.minX...rect.maxX {
                                let cell = CellPosition(x: x, y: y)
                                guard generator.creatureSiteAdmits(band: nominalBand, at: cell) else {
                                    return XCTFail("seed \(planSeed): \(cell) does not admit band \(nominalBand)")
                                }
                                if admittedBands(at: cell, generator: generator).count == 2 { mixedCells += 1 }
                            }
                        }
                    }
                }
                XCTAssertGreaterThan(mixedCells, 0, "seed \(planSeed) row offset \(rowOffset): no mixed cell")
            }
        }
    }

    /// For boundaries 1, 4 and 7, the first 8 chunks of `straddlingChunks`
    /// with a spawn and a mixed anchor, taken seed by seed (one seed can
    /// hold fewer than 8 at a boundary), give the same
    /// list on a fresh generator, after their 8 neighbors on another, and from
    /// the one-pass content and plan.
    func testZoneChunkPlansDoNotDependOnNeighbors() {
        for k in [1, 4, 7] {
            var checked = 0
            for planSeed in DailyWorld.seeds where checked < 8 {
                let lookup = Generator(seed: planSeed)
                var chunks: [ChunkPosition] = []
                for chunk in straddlingChunks(k: k) where checked + chunks.count < 8 {
                    let mixedAnchor = (0..<Generator.maxCreatureSpawnsPerChunk).contains { slotIndex in
                        let cell = anchor(chunk, slot: slotIndex, generator: lookup).cell
                        return lookup.bandBlend(atX: cell.x, depth: -1 - cell.y).isMixed
                    }
                    if mixedAnchor && !lookup.creatureSpawns(in: chunk).isEmpty { chunks.append(chunk) }
                }
                checked += chunks.count
                for chunk in chunks {
                    let alone = Generator(seed: planSeed).creatureSpawns(in: chunk)
                    let fresh = Generator(seed: planSeed)
                    for dy in -1...1 {
                        for dx in -1...1 where !(dx == 0 && dy == 0) {
                            _ = fresh.creatureSpawns(in: ChunkPosition(x: chunk.x + dx, y: chunk.y + dy))
                        }
                    }
                    XCTAssertEqual(fresh.creatureSpawns(in: chunk), alone, "neighbors changed chunk \(chunk)")
                    XCTAssertEqual(Generator(seed: planSeed).simulationChunkContentAndCreatureSpawns(at: chunk)
                                       .creatureSpawns,
                                   alone, "one-pass plan of chunk \(chunk)")
                }
            }
            XCTAssertEqual(checked, 8, "boundary \(k)")
        }
    }

    // MARK: - Roster band

    /// Per seed, over the real first draws of both slots of every chunk of
    /// `straddlingChunks(k:)` for every boundary k: anchors 64 or more rows
    /// above boundary k draw band k - 1, those 63 or more below it band k, and
    /// the 2,000 or more mixed anchors between draw k - 1 or k, the deeper
    /// band with a share within 0.1 of their mean weight / 256, overall and
    /// in each third of the zone.
    func testMixedAnchorsDrawTheDeeperRosterByWeight() {
        for planSeed in DailyWorld.seeds {
            let generator = Generator(seed: planSeed)
            // Per third of the zone (offsets -63...-22, -21...20, 21...62):
            // mixed anchors, deeper rosters drawn, summed weights.
            var counts = [0, 0, 0]
            var deeper = [0, 0, 0]
            var weights = [0, 0, 0]
            for k in 1..<Generator.bandCount {
                for chunk in straddlingChunks(k: k) {
                    for slotIndex in 0..<Generator.maxCreatureSpawnsPerChunk {
                        let cell = anchor(chunk, slot: slotIndex, generator: generator).cell
                        let depth = -1 - cell.y
                        let offset = depth - generator.bandBoundaryDepth(k, atX: cell.x)
                        let band = rosterBand(chunk, slot: slotIndex, generator: generator)
                        if offset <= -64 {
                            XCTAssertEqual(band, k - 1, "seed \(planSeed) \(cell) offset \(offset)")
                        } else if offset >= 63 {
                            XCTAssertEqual(band, k, "seed \(planSeed) \(cell) offset \(offset)")
                        } else {
                            XCTAssertTrue([k - 1, k].contains(band), "seed \(planSeed) \(cell) band \(band)")
                            let third = (offset + 63) / 42
                            counts[third] += 1
                            weights[third] += generator.bandBlend(atX: cell.x, depth: depth).deeperWeight
                            if band == k { deeper[third] += 1 }
                        }
                    }
                }
            }
            let total = counts.reduce(0, +)
            XCTAssertGreaterThanOrEqual(total, 2_000, "seed \(planSeed)")
            var report: [String] = []
            for (label, indices) in [("all", 0..<3), ("third 0", 0..<1), ("third 1", 1..<2), ("third 2", 2..<3)] {
                let count = Double(indices.reduce(0) { $0 + counts[$1] })
                let share = Double(indices.reduce(0) { $0 + deeper[$1] }) / count
                let expected = Double(indices.reduce(0) { $0 + weights[$1] }) / count / 256
                XCTAssertEqual(share, expected, accuracy: 0.1, "seed \(planSeed) \(label)")
                report.append("\(label) \(Int(count)) \(String(format: "%.4f", share)) \(String(format: "%.4f", expected))")
            }
            print("StreamedCreatureSpawnPlan seed \(String(planSeed, radix: 16)) mixed anchors, deeper share, "
                  + "mean weight / 256: " + report.joined(separator: "; "))
        }
    }

    /// Over the same real first draws, a mixed blend of weight w draws the
    /// deeper band with a share within 0.02 of w / 256, and an unmixed blend
    /// always its band.
    func testFixedWeightsSplitTheRealDrawsByWeight() {
        let generator = Generator(seed: seed)
        var draws: [UInt64] = []
        for k in 1..<Generator.bandCount {
            for chunk in straddlingChunks(k: k) {
                for slotIndex in 0..<Generator.maxCreatureSpawnsPerChunk {
                    draws.append(anchor(chunk, slot: slotIndex, generator: generator).draw)
                }
            }
        }
        XCTAssertGreaterThan(draws.count, 10_000)
        for weight in [1, 64, 128, 192, 255] {
            let blend = Generator.BandBlend(shallowerBand: 2, deeperBand: 3, deeperWeight: weight)
            let deeper = draws.filter { Generator.creatureRosterBand(blend: blend, anchorDraw: $0) == 3 }.count
            XCTAssertEqual(Double(deeper) / Double(draws.count), Double(weight) / 256, accuracy: 0.02, "weight \(weight)")
        }
        let unmixed = Generator.BandBlend(shallowerBand: 4, deeperBand: 4, deeperWeight: 256)
        XCTAssertTrue(draws.allSatisfy { Generator.creatureRosterBand(blend: unmixed, anchorDraw: $0) == 4 })
    }

    // MARK: - Blend zones

    /// Whether the cells `chunk`'s plan reads (the chunk plus
    /// `creatureRuleMargin`) hold a mixed cell, from `bandBoundaryDepth` alone:
    /// a cell at depth d of column x is mixed when -64 < d - boundary k < 63
    /// for k = d / `bandSpacing`.
    private func windowHoldsMixedCell(_ chunk: ChunkPosition, generator: Generator) -> Bool {
        let margin = Generator.creatureRuleMargin
        let shallowest = -1 - (chunk.y * chunkSize + chunkSize - 1 + margin)
        let deepest = -1 - (chunk.y * chunkSize - margin)
        for x in (chunk.x * chunkSize - margin)...(chunk.x * chunkSize + chunkSize - 1 + margin) {
            for k in 1..<Generator.bandCount {
                let boundary = generator.bandBoundaryDepth(k, atX: x)
                let low = max(shallowest, boundary - 63, Generator.bandSpacing * k)
                let high = min(deepest, boundary + 62, Generator.bandSpacing * k + Generator.bandSpacing - 1)
                if low <= high { return true }
            }
        }
        return false
    }

    /// 5 chunks with spawns per band whose plan windows hold no mixed cell:
    /// one in the band's middle, two on the nearest clean chunk row above its
    /// bottom boundary's zone (the world's bottom row for band 7) and two on
    /// the nearest clean row below its top boundary's zone (the top row for
    /// band 0). Each walks the columns from its own start to the first such
    /// chunk with a spawn; every chunk it passes is clean, so a plan change
    /// inside the blend windows cannot move the choice.
    private func chunksOutsideBlendWindows(generator: Generator) -> [ChunkPosition] {
        let rows = StreamedWorld.worldChunks.y
        var chunks: [ChunkPosition] = []
        for band in 0..<Generator.bandCount {
            for index in 0..<5 {
                let firstX = (37 * band + 51 * index + 7) % 256
                var found: ChunkPosition?
                // The nearest clean row first, then up to 7 rows further
                // into the band when no column of it has a spawn.
                for extraRows in 0..<8 where found == nil {
                    for column in StreamedWorld.worldChunks.x where found == nil {
                        let chunkX = (firstX + column) % 256
                        let x = chunkX * chunkSize + chunkSize / 2
                        let startDepth: Int
                        let step: Int
                        switch index {
                        case 0:
                            startDepth = Generator.bandSpacing * band + Generator.bandSpacing / 2
                            step = -1
                        case 1, 2:
                            startDepth = band == Generator.bandCount - 1
                                ? Generator.bandSpacing * Generator.bandCount - 1
                                : generator.bandBoundaryDepth(band + 1, atX: x) - 64
                            step = 1
                        default:
                            startDepth = band == 0 ? 0 : generator.bandBoundaryDepth(band, atX: x) + 63
                            step = -1
                        }
                        var chunk = ChunkPosition(x: chunkX, y: (-1 - startDepth) >> 6)
                        while windowHoldsMixedCell(chunk, generator: generator) {
                            chunk = ChunkPosition(x: chunkX, y: chunk.y + step)
                        }
                        chunk = ChunkPosition(x: chunkX, y: chunk.y + extraRows * step)
                        guard rows.contains(chunk.y), !windowHoldsMixedCell(chunk, generator: generator) else {
                            continue
                        }
                        if !generator.creatureSpawns(in: chunk).isEmpty { found = chunk }
                    }
                }
                guard let chunk = found else {
                    XCTFail("band \(band) index \(index): no clean chunk with a spawn")
                    continue
                }
                chunks.append(chunk)
            }
        }
        return chunks
    }

    /// FNV-1a 64 over each chunk of `chunksOutsideBlendWindows` (x, y, spawn
    /// count, then every spawn's kind name, x and y) per seed, for seeds 1
    /// and `pinnedSeed`, split into the shallow bands 0-1 (the first 10 chunks) and
    /// the deep bands 2-7 (the other 30). Bands 0-1 hold no ranged kind; their
    /// plans move only through the safe distance.
    private let expectedShallowBandPlanFingerprints: [UInt64] = [0xBF1C_1E1D_FB51_4C05, 0x1C0F_3FBC_117C_7247]
    private let expectedDeepBandPlanFingerprints: [UInt64] = [0xCC4C_F721_1DF0_C624, 0x4FC3_4576_A170_31FF]
    private let shallowPlanChunkCount = 10

    func testCreaturePlansOutsideBlendWindowsMatchTheirPins() {
        var spawnCounts: [Int] = []
        var shallow: [UInt64] = []
        var deep: [UInt64] = []
        for planSeed in [UInt64(1), pinnedSeed] {
            let generator = Generator(seed: planSeed)
            let chunks = chunksOutsideBlendWindows(generator: generator)
            XCTAssertEqual(chunks.count, 40, "seed \(planSeed)")
            let shallowPlan = planFingerprint(of: Array(chunks.prefix(shallowPlanChunkCount)), generator: generator)
            let deepPlan = planFingerprint(of: Array(chunks.dropFirst(shallowPlanChunkCount)), generator: generator)
            shallow.append(shallowPlan.hash)
            deep.append(deepPlan.hash)
            spawnCounts.append(shallowPlan.spawnCount + deepPlan.spawnCount)
        }
        XCTAssertTrue(spawnCounts.allSatisfy { $0 >= 40 }, "a chunk without spawns: \(spawnCounts)")
        XCTAssertEqual(shallow, expectedShallowBandPlanFingerprints,
                       "plans of bands 0-1 outside the blend windows changed (spawns \(spawnCounts)): "
                           + shallow.map { String(format: "0x%016llX", $0) }.joined(separator: ", "))
        XCTAssertEqual(deep, expectedDeepBandPlanFingerprints,
                       "plans of bands 2-7 outside the blend windows changed (spawns \(spawnCounts)): "
                           + deep.map { String(format: "0x%016llX", $0) }.joined(separator: ", "))
    }

    private func planFingerprint(of chunks: [ChunkPosition], generator: Generator) -> (hash: UInt64, spawnCount: Int) {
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
        var spawnCount = 0
        for chunk in chunks {
            let spawns = generator.creatureSpawns(in: chunk)
            spawnCount += spawns.count
            mix(Int32(chunk.x))
            mix(Int32(chunk.y))
            mix(UInt8(spawns.count))
            for spawn in spawns {
                spawn.kind.rawValue.utf8.forEach { mix($0) }
                mix(UInt8(0))
                mix(Int32(spawn.cell.x))
                mix(Int32(spawn.cell.y))
            }
        }
        return (hash, spawnCount)
    }

    // MARK: - Sites

    /// A spawn's cell is a site of its entry with no earlier spawn and is not
    /// one once the spawn is earlier; no entry of its band has a site whose
    /// body and floor meet the spawn's.
    func testEarlierSpawnRemovesOverlappingSites() throws {
        let generator = Generator(seed: seed)
        var first: (chunk: ChunkPosition, spawn: StreamedCreatureSpawn)?
        sweep: for band in 0..<Generator.bandCount {
            for chunk in sweepChunks(band: band) {
                if let spawn = generator.creatureSpawns(in: chunk).first {
                    first = (chunk, spawn)
                    break sweep
                }
            }
        }
        let found = try XCTUnwrap(first)
        let cells = CreatureCellWindow(generator: generator, chunk: found.chunk)
        let exclusion = StartExclusion(generator: generator, chunk: found.chunk)
        let band = try XCTUnwrap(rosterBands([found.spawn], chunk: found.chunk, generator: generator)[0])
        let entry = try XCTUnwrap(slot(kind: found.spawn.kind, band: band))
        let alone = generator.creatureSpawnSites(for: entry, band: band, chunk: found.chunk, cells: cells,
                                                 exclusion: exclusion, earlier: [])
        XCTAssertTrue(alone.contains(found.spawn.cell))
        let after = generator.creatureSpawnSites(for: entry, band: band, chunk: found.chunk, cells: cells,
                                                 exclusion: exclusion, earlier: [found.spawn])
        XCTAssertFalse(after.contains(found.spawn.cell))
        let spawnFootprint = footprint(found.spawn)
        for other in Generator.creatureRosterTable[band] {
            let sites = generator.creatureSpawnSites(for: other, band: band, chunk: found.chunk, cells: cells,
                                                     exclusion: exclusion, earlier: [found.spawn])
            for site in sites {
                let siteFootprint = footprint(StreamedCreatureSpawn(kind: other.kind, cell: site))
                XCTAssertFalse(intersects(siteFootprint, spawnFootprint), "\(other.kind) at \(site)")
            }
        }
    }

    /// The first chunk with two spawns in a walk through the nominal rows of
    /// bands 0 and 3, at most 65,536 chunks.
    private func twoSpawnChunk(generator: Generator) -> (chunk: ChunkPosition, spawns: [StreamedCreatureSpawn])? {
        var visited = 0
        for band in [0, 3] {
            for row in nominalChunkRows(band: band) {
                for x in StreamedWorld.worldChunks.x {
                    guard visited < 65_536 else { return nil }
                    visited += 1
                    let chunk = ChunkPosition(x: x, y: row)
                    let spawns = generator.creatureSpawns(in: chunk)
                    if spawns.count == 2 { return (chunk, spawns) }
                }
            }
        }
        return nil
    }

    /// In the first two-spawn chunk the spawns are disjoint, and slot 1's third
    /// draw, modulo its site count with slot 0's spawn earlier, picks the
    /// second spawn's cell.
    func testSecondSlotDrawsAmongSitesLeftByTheFirst() throws {
        let generator = Generator(seed: seed)
        let found = try XCTUnwrap(twoSpawnChunk(generator: generator))
        XCTAssertFalse(intersects(footprint(found.spawns[0]), footprint(found.spawns[1])))
        assertValid(found.spawns, chunk: found.chunk, generator: generator)
        var random = SplitMix64(seed: Generator.creatureSlotSeed(seed: seed, chunk: found.chunk, slot: 1))
        _ = random.next()
        let band = rosterBand(found.chunk, slot: 1, generator: generator)
        _ = random.next()
        let siteDraw = random.next()
        let entry = try XCTUnwrap(slot(kind: found.spawns[1].kind, band: band))
        let sites = generator.creatureSpawnSites(
            for: entry, band: band, chunk: found.chunk,
            cells: CreatureCellWindow(generator: generator, chunk: found.chunk),
            exclusion: StartExclusion(generator: generator, chunk: found.chunk), earlier: [found.spawns[0]])
        XCTAssertFalse(sites.isEmpty)
        XCTAssertEqual(sites[Int(siteDraw % UInt64(sites.count))], found.spawns[1].cell)
    }

    // MARK: - Constants and bounds

    func testSafeDistanceCoversEveryRosteredDetectionRadius() {
        let radius = rosters.flatMap { $0 }.map { species(for: $0.kind).detectionRadius }.max() ?? 0
        XCTAssertGreaterThan(radius, 0)
        XCTAssertGreaterThanOrEqual(StreamedWorldGenerator.creatureSafeDistance, radius)
    }

    /// The two kinds the docs call impossible on generated terrain: every
    /// slimeskimmer needs a slime floor cell, which never blocks, and band 7's
    /// crystalstalker needs crystal, which no band's pockets hold.
    func testSlimeskimmerAndBandSevenCrystalstalkerCannotSpawnOnGeneratedTerrain() {
        let slimeskimmers = rosters.flatMap { $0 }.filter { $0.kind == .slimeskimmer }
        XCTAssertFalse(slimeskimmers.isEmpty)
        XCTAssertTrue(slimeskimmers.allSatisfy { $0.spawnRules.contains("inSlime") })
        XCTAssertFalse(Material.slime.blocksCharacter)
        let crystalstalkers = rosters[Generator.bandCount - 1].filter { $0.kind == .crystalstalker }
        XCTAssertFalse(crystalstalkers.isEmpty)
        XCTAssertTrue(crystalstalkers.allSatisfy { $0.spawnRules.contains("inCrystal") })
        for band in 0..<Generator.bandCount {
            XCTAssertFalse(Generator.pocketMaterials(band: band).contains(.crystal), "band \(band)")
        }
    }

    func testChunksOutsideTheWorldHaveNoSpawns() {
        let generator = Generator(seed: seed)
        for chunk in [ChunkPosition(x: -1, y: -100), ChunkPosition(x: 256, y: -100),
                      ChunkPosition(x: 100, y: 0), ChunkPosition(x: 100, y: -513)] {
            XCTAssertEqual(generator.creatureSpawns(in: chunk), [], "chunk \(chunk)")
        }
    }
}
