import XCTest
@testable import SimulationCore

/// The streamed world's creature spawn plan is a pure function of (seed,
/// chunk): every spawn stands on a blocking floor in an empty body in the
/// generated chunk, belongs to its band's roster, keeps the safe distance from
/// every `StreamedRun.Start`, and no chunk exceeds the bound.
final class StreamedCreatureSpawnPlanTests: XCTestCase {
    private typealias Generator = StreamedWorldGenerator

    private let seed: UInt64 = 0x5717_EA3D_0000_0001
    private let chunkSize = 64
    private let distance = StreamedWorldGenerator.creatureSafeDistance
    private let sweepChunkCount = 4_096
    /// Each band's roster straight from `CaveBiomeRoster`, independent of the
    /// plan's own table.
    private let rosters = (0..<StreamedWorldGenerator.bandCount).map {
        CaveBiomeRoster.config(forLevel: $0 + 1, height: 128).creatureRoster
    }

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

    /// Checks the bound, and for every spawn: inside the chunk, empty body and
    /// blocking floor in `simulationChunkContent(at:)`, kind in the roster of
    /// the band of its cell with every rule holding on `material(at:)`, and no
    /// overlap with an earlier spawn's body and floor.
    private func assertValid(_ spawns: [StreamedCreatureSpawn], chunk: ChunkPosition, generator: Generator,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertLessThanOrEqual(spawns.count, Generator.maxCreatureSpawnsPerChunk, "chunk \(chunk)",
                                 file: file, line: line)
        guard !spawns.isEmpty else { return }
        let rect = chunkRect(chunk)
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
            let band = generator.band(at: spawn.cell)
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

    /// The kinds the slots of `chunk` roll before any terrain is read, with
    /// the band of each slot's anchor.
    private func rolledKinds(_ chunk: ChunkPosition, generator: Generator) -> [(kind: Creature.Kind, band: Int)] {
        (0..<Generator.maxCreatureSpawnsPerChunk).compactMap { (slotIndex: Int) -> (kind: Creature.Kind, band: Int)? in
            var random = SplitMix64(seed: Generator.creatureSlotSeed(seed: generator.seed, chunk: chunk, slot: slotIndex))
            let anchorDraw = random.next()
            let anchor = CellPosition(x: chunk.x * chunkSize + Int(anchorDraw & 63),
                                      y: chunk.y * chunkSize + Int((anchorDraw >> 6) & 63))
            let band = generator.band(at: anchor)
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
                starts.append(startBody(CellPosition(x: generator.corridorCenterX(atY: y) - FixtureCharacter.width / 2,
                                                     y: y)))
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
    /// band has a spawn, and the measured density per band is printed next to
    /// the roster target W_b / 128.
    func testSweepHoldsEveryRuleInEveryBandAndPrintsDensity() {
        let generator = Generator(seed: seed)
        var twoSpawnChunks = 0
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
            let target = rosters[band].reduce(0.0) { $0 + Double($1.countBudget) * $1.depthScaling } / 128
            let measured = Double(spawnCount) / Double(chunks.count)
            let kinds = rosters[band].map { "\($0.kind.rawValue) \(placed[$0.kind] ?? 0)/\(rolled[$0.kind] ?? 0)" }
            report.append("\(band) \(chunks.count) \(spawnCount) \(String(format: "%.4f", measured)) "
                          + "\(String(format: "%.4f", target)) \(String(format: "%.2f", measured / target)) "
                          + kinds.joined(separator: ", "))
        }
        report.append("two-spawn chunks: \(twoSpawnChunks)")
        print("StreamedCreatureSpawnPlan sweep (seed \(String(seed, radix: 16)))\n" + report.joined(separator: "\n"))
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
        let second = Generator(seed: 0x5717_EA3D_0000_0002)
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

    /// Exact lists for five chunks of `seed`, recorded from the plan as
    /// implemented; any change to the hash, draws, roster table, site rules
    /// or exclusion moves at least one of them.
    func testPinnedChunksKeepTheirExactLists() {
        let generator = Generator(seed: seed)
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
    /// bodies from row -23 up and still agrees with the oracle (the pad may
    /// exclude); the bottom chunk gives nil everywhere and excludes nothing.
    func testRowsWithoutCorridorStartsGiveNoCorridorRange() throws {
        let generator = Generator(seed: seed)
        let top = ChunkPosition(x: generator.corridorCenterX(atY: -32) / chunkSize, y: -1)
        let topExclusion = StartExclusion(generator: generator, chunk: top)
        for size in Self.bodySizes {
            for y in (chunkRect(top).minY + 1)...(chunkRect(top).maxY - size.height + 1) {
                let range = topExclusion.corridorCenterRange(bodyMinY: y, height: size.height)
                XCTAssertEqual(range == nil, y > -24, "row \(y) height \(size.height): \(String(describing: range))")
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

    /// Across every band boundary each spawn belongs to the roster of the band
    /// of its own cell, and both bands keep spawns.
    func testChunksAcrossBandBoundariesUseTheBandOfTheSpawnCell() {
        let generator = Generator(seed: seed)
        for k in 1..<Generator.bandCount {
            var bandsSeen = Set<Int>()
            for chunk in straddlingChunks(k: k) {
                let spawns = generator.creatureSpawns(in: chunk)
                assertValid(spawns, chunk: chunk, generator: generator)
                for spawn in spawns { bandsSeen.insert(generator.band(at: spawn.cell)) }
            }
            XCTAssertTrue(bandsSeen.contains(k - 1), "boundary \(k): no spawn in band \(k - 1)")
            XCTAssertTrue(bandsSeen.contains(k), "boundary \(k): no spawn in band \(k)")
        }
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
        let band = generator.band(at: found.spawn.cell)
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
        let anchorDraw = random.next()
        let anchor = CellPosition(x: found.chunk.x * chunkSize + Int(anchorDraw & 63),
                                  y: found.chunk.y * chunkSize + Int((anchorDraw >> 6) & 63))
        let band = generator.band(at: anchor)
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
