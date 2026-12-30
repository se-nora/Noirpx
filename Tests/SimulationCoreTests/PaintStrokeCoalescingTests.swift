import WorldTestSupport
import XCTest
@testable import SimulationCore

/// Consecutive strokes of a tick that write alike are filled as one union of
/// their rows; every cell ends as if the strokes applied one by one.
final class PaintStrokeCoalescingTests: XCTestCase {
    private func p(_ x: Int, _ y: Int) -> CellPosition { .init(x: x, y: y) }

    /// Strokes that never write alike with their neighbours when a clip of
    /// every chunk alternates with no clip, so each one is a run of its own.
    private let everywhere = ChunkRegion(x: -20_000...20_000, y: -20_000...20_000)

    private func random(in range: ClosedRange<Int>, using generator: inout SplitMix64) -> Int {
        range.lowerBound + Int(generator.next() % UInt64(range.count))
    }

    /// A drag of `count` chained segments starting in -100...100, each moving
    /// at most `step` cells per axis and staying within `limit` of the origin.
    private func drag(count: Int, step: Int, limit: Int, seed: UInt64) -> [(from: CellPosition, to: CellPosition)] {
        var generator = SplitMix64(seed: seed)
        var from = p(random(in: -100...100, using: &generator), random(in: -100...100, using: &generator))
        var segments: [(from: CellPosition, to: CellPosition)] = []
        for _ in 0..<count {
            let x = min(max(from.x + random(in: -step...step, using: &generator), -limit), limit)
            let y = min(max(from.y + random(in: -step...step, using: &generator), -limit), limit)
            segments.append((from: from, to: p(x, y)))
            from = p(x, y)
        }
        return segments
    }

    private func cells(of rows: [BrushRow]) -> Set<CellPosition> {
        var cells = Set<CellPosition>()
        for row in rows {
            for x in row.x {
                cells.insert(p(x, row.y))
            }
        }
        return cells
    }

    private func fill(_ sim: inout Simulation, _ material: Material, x: ClosedRange<Int>, y: ClosedRange<Int>) {
        for cellY in y {
            for cellX in x {
                sim.set(material, at: p(cellX, cellY))
            }
        }
    }

    /// The box around the strokes' end points, widened by `margin`.
    private func box(of strokes: [PaintStroke], margin: Int) -> CellRect {
        let xs = strokes.flatMap { [$0.from.x, $0.to.x] }
        let ys = strokes.flatMap { [$0.from.y, $0.to.y] }
        return CellRect(minX: xs.min()! - margin, minY: ys.min()! - margin,
                        maxX: xs.max()! + margin, maxY: ys.max()! + margin)
    }

    private func firstMaterialMismatch(_ subject: Simulation, _ reference: Simulation, in box: CellRect) -> String? {
        for y in box.minY...box.maxY {
            for x in box.minX...box.maxX {
                let subjectMaterial = subject.material(at: p(x, y))
                let referenceMaterial = reference.material(at: p(x, y))
                if subjectMaterial != referenceMaterial {
                    return "(\(x), \(y)): \(subjectMaterial) instead of \(referenceMaterial)"
                }
            }
        }
        return nil
    }

    // MARK: Row union

    func testUnionRowsAreSortedDisjointAndCoverEveryStrokeCell() {
        let dabs = (0..<16).map { index in
            PaintStroke(from: p(index % 4 * 40 - 70, index / 4 * 40 - 70), to: p(index % 4 * 40 - 70, index / 4 * 40 - 70),
                        radius: 8, material: .solid)
        }
        var cases: [[PaintStroke]] = [dabs]
        for radius in [1, 3, 8] {
            for count in [1, 4, 16] {
                let segments = drag(count: count, step: 40, limit: 400, seed: UInt64(radius * 100 + count))
                cases.append(segments.map { PaintStroke(from: $0.from, to: $0.to, radius: radius, material: .solid) })
            }
        }
        // Crossing the chunk edges around the origin in negative coordinates.
        cases.append([PaintStroke(from: p(-70, -3), to: p(5, 2), radius: 3, material: .solid),
                      PaintStroke(from: p(5, 2), to: p(-1, -66), radius: 3, material: .solid)])

        for strokes in cases {
            let union = PaintStroke.unionRows(of: strokes[...])
            for (previous, next) in zip(union, union.dropFirst()) {
                XCTAssertTrue(previous.y < next.y || (previous.y == next.y && next.x.lowerBound > previous.x.upperBound + 1),
                              "\(previous) then \(next)")
            }
            var expected = Set<CellPosition>()
            for stroke in strokes {
                expected.formUnion(cells(of: BrushShape.strokeRows(from: stroke.from, to: stroke.to, radius: stroke.radius)))
            }
            XCTAssertEqual(cells(of: union), expected)
            XCTAssertEqual(union.reduce(0) { $0 + $1.x.count }, expected.count, "each cell once")
            if strokes.count == 1, let stroke = strokes.first {
                XCTAssertEqual(union, BrushShape.strokeRows(from: stroke.from, to: stroke.to, radius: stroke.radius))
            }
        }
    }

    /// The radius term is checked only here: a stroke's cells already differ
    /// with its radius, so no cell state shows whether radius splits a run.
    func testWritesAlikeComparesMaterialRadiusClipAndBody() {
        let clip = ChunkRegion(x: -1...1, y: -1...1)
        let body = CellRect(minX: -2, minY: -4, maxX: 2, maxY: 4)
        let base = PaintStroke(from: p(0, 0), to: p(10, 3), radius: 8, material: .solid, clip: clip, characterBody: body)
        let cases: [(PaintStroke, Bool, String)] = [
            (base, true, "same stroke"),
            (PaintStroke(from: p(-30, 7), to: p(4, -9), radius: 8, material: .solid, clip: clip, characterBody: body),
             true, "other end points"),
            (PaintStroke(from: p(0, 0), to: p(10, 3), radius: 8, material: .crystal, clip: clip, characterBody: body),
             false, "material"),
            (PaintStroke(from: p(0, 0), to: p(10, 3), radius: 9, material: .solid, clip: clip, characterBody: body),
             false, "radius"),
            (PaintStroke(from: p(0, 0), to: p(10, 3), radius: 8, material: .solid, clip: nil, characterBody: body),
             false, "no clip"),
            (PaintStroke(from: p(0, 0), to: p(10, 3), radius: 8, material: .solid,
                         clip: ChunkRegion(x: -1...1, y: -1...2), characterBody: body), false, "other clip"),
            (PaintStroke(from: p(0, 0), to: p(10, 3), radius: 8, material: .solid, clip: clip, characterBody: nil),
             false, "no body"),
            (PaintStroke(from: p(0, 0), to: p(10, 3), radius: 8, material: .solid, clip: clip,
                         characterBody: CellRect(minX: -2, minY: -4, maxX: 3, maxY: 4)), false, "other body"),
        ]
        for (other, alike, label) in cases {
            XCTAssertEqual(base.writesAlike(other), alike, label)
            XCTAssertEqual(other.writesAlike(base), alike, label)
        }
    }

    // MARK: Cell identity

    private enum Mode: CaseIterable {
        case paint, erase, alternatingMaterials, alternatingClips, sharedClip, alternatingBodies, sharedBody,
             materialCycle, seededMaterialRuns
    }

    private func strokes(_ mode: Mode, segments: [(from: CellPosition, to: CellPosition)], radius: Int,
                         seed: UInt64) -> [PaintStroke] {
        let start = segments[0].from
        let bodies = [CellRect(minX: start.x - 12, minY: start.y - 20, maxX: start.x + 12, maxY: start.y + 20),
                      CellRect(minX: start.x, minY: start.y - 6, maxX: start.x + 40, maxY: start.y + 6)]
        let clips = [ChunkRegion(x: -8...0, y: -8...7), ChunkRegion(x: -1...7, y: -8...0)]
        let cycle: [Material] = [.solid, .solid, .crystal, .crystal, .solid]
        var materialRuns: [Material] = []
        var generator = SplitMix64(seed: seed)
        while materialRuns.count < segments.count {
            let material = [Material.solid, .crystal, .empty][random(in: 0...2, using: &generator)]
            materialRuns += repeatElement(material, count: random(in: 1...4, using: &generator))
        }
        return segments.enumerated().map { index, segment in
            var material = Material.solid
            var clip: ChunkRegion?
            var body: CellRect?
            switch mode {
            case .paint: break
            case .erase: material = .empty
            case .alternatingMaterials: material = index % 2 == 0 ? .solid : .crystal
            case .alternatingClips: clip = clips[index % 2]
            case .sharedClip: clip = ChunkRegion(x: -1...0, y: -1...0)
            case .alternatingBodies: body = bodies[index % 2]
            case .sharedBody: body = bodies[0]
            case .materialCycle: material = cycle[index % cycle.count]
            case .seededMaterialRuns: material = materialRuns[index]
            }
            return PaintStroke(from: segment.from, to: segment.to, radius: radius, material: material,
                               clip: clip, characterBody: body)
        }
    }

    /// The strokes one at a time, cell by cell, with the clip and body skips:
    /// independent of `unionRows` and of the merged fill.
    private func applyCellByCell(_ strokes: [PaintStroke], to sim: inout Simulation) {
        for stroke in strokes {
            let blockedBody = stroke.material.blocksCharacter ? stroke.characterBody : nil
            for row in BrushShape.strokeRows(from: stroke.from, to: stroke.to, radius: stroke.radius) {
                for x in row.x {
                    let cell = p(x, row.y)
                    if let clip = stroke.clip, !clip.contains(ChunkPosition(cell: cell)) { continue }
                    if let blockedBody, blockedBody.contains(cell) { continue }
                    sim.set(stroke.material, at: cell)
                }
            }
        }
    }

    private func assertMatchesReference(_ strokes: [PaintStroke], preFill: (inout Simulation, CellRect) -> Void,
                                        label: String) throws {
        let compared = box(of: strokes, margin: strokes[0].radius + 2)
        var subject = Simulation(seed: 1)
        var reference = Simulation(seed: 1)
        preFill(&subject, compared)
        preFill(&reference, compared)
        for stroke in strokes {
            try subject.enqueuePaintStroke(stroke, tick: 1)
        }
        try subject.advance()
        applyCellByCell(strokes, to: &reference)
        let mismatch = firstMaterialMismatch(subject, reference, in: compared)
        XCTAssertNil(mismatch, label)
    }

    func testMergedStrokesMatchAnIndependentReferenceCellForCell() throws {
        for mode in Mode.allCases {
            for radius in [1, 32, 128] {
                for count in [1, 4, 16] {
                    let seed = UInt64(radius * 1_000 + count)
                    let segments = drag(count: count, step: radius == 128 ? 16 : 40, limit: 500 - radius, seed: seed)
                    let queued = strokes(mode, segments: segments, radius: radius, seed: seed)
                    try assertMatchesReference(queued, preFill: { sim, compared in
                        switch mode {
                        case .erase:
                            fill(&sim, .solid, x: compared.minX...compared.maxX, y: compared.minY...compared.maxY)
                        case .materialCycle, .seededMaterialRuns:
                            let middle = (compared.minY + compared.maxY) / 2
                            fill(&sim, .solid, x: compared.minX...compared.maxX, y: compared.minY...middle)
                        case .paint, .alternatingMaterials, .alternatingClips, .sharedClip, .alternatingBodies,
                             .sharedBody:
                            break
                        }
                    }, label: "\(mode) radius \(radius) count \(count)")
                }
            }
        }
    }

    func testDisjointDabsMatchAnIndependentReferenceCellForCell() throws {
        // Four dabs per row band: one union row holds several ranges.
        let strokes = (0..<16).map { index in
            PaintStroke(from: p(index % 4 * 40 - 70, index / 4 * 40 - 70), to: p(index % 4 * 40 - 70, index / 4 * 40 - 70),
                        radius: 8, material: .solid)
        }
        try assertMatchesReference(strokes, preFill: { _, _ in }, label: "dabs")
    }

    // MARK: Run order

    func testRunsApplyInQueueOrder() throws {
        let first = [PaintStroke(from: p(-30, 0), to: p(0, 0), radius: 8, material: .solid),
                     PaintStroke(from: p(0, 0), to: p(0, 20), radius: 8, material: .solid)]
        let second = [PaintStroke(from: p(-10, 5), to: p(10, 5), radius: 8, material: .crystal),
                      PaintStroke(from: p(10, 5), to: p(10, 25), radius: 8, material: .crystal)]
        let third = [PaintStroke(from: p(5, 10), to: p(25, 10), radius: 6, material: .solid),
                     PaintStroke(from: p(25, 10), to: p(25, -5), radius: 6, material: .solid)]
        var sim = Simulation(seed: 1)
        for stroke in first + second + third {
            try sim.enqueuePaintStroke(stroke, tick: 1)
        }
        try sim.advance()

        func covered(_ strokes: [PaintStroke]) -> Set<CellPosition> {
            cells(of: strokes.flatMap { BrushShape.strokeRows(from: $0.from, to: $0.to, radius: $0.radius) })
        }
        let firstCells = covered(first)
        let secondCells = covered(second)
        let thirdCells = covered(third)
        XCTAssertFalse(firstCells.isDisjoint(with: secondCells))
        XCTAssertFalse(secondCells.isDisjoint(with: thirdCells))
        for cell in firstCells.union(secondCells).union(thirdCells) {
            let expected: Material = secondCells.contains(cell) && !thirdCells.contains(cell) ? .crystal : .solid
            XCTAssertEqual(sim.material(at: cell), expected, "\(cell)")
        }
    }

    func testASpellCommandOnTheSameTickWinsOverMergedStrokes() throws {
        var sim = Simulation(seed: 1)
        try sim.enqueue(SimulationCommand(tick: 1, position: p(0, 0), material: .fire, isSpellCommand: true))
        for (from, to) in [(p(-3, 0), p(0, 0)), (p(0, 0), p(3, 0)), (p(0, -3), p(0, 0)), (p(0, 0), p(0, 3))] {
            try sim.enqueuePaintStroke(PaintStroke(from: from, to: to, radius: 4, material: .solid), tick: 1)
        }
        try sim.advance()
        XCTAssertEqual(sim.material(at: p(0, 0)), .fire)
        XCTAssertEqual(sim.material(at: p(2, 0)), .solid)
    }

    // MARK: Full state

    private let heldMotion = MaterialMotionState(velocityYQ8: 300, travelRemainderQ8: 17)

    /// Sand falling onto a floor beside water, and a rock block whose cells
    /// hold motion that a rock repaint keeps.
    private func dynamicScene() -> Simulation {
        var sim = Simulation(seed: 1)
        fill(&sim, .solid, x: -140...10, y: -100...(-100))
        fill(&sim, .sand, x: -80...(-48), y: -72...(-56))
        fill(&sim, .water, x: -60...(-30), y: -99...(-90))
        fill(&sim, .solid, x: -200...(-170), y: -40...(-20))
        for y in -72...(-56) {
            for x in -80...(-48) where (x + y) % 3 == 0 {
                sim.setMotionState(MaterialMotionState(velocityYQ8: -512, travelRemainderQ8: 64), at: p(x, y))
            }
        }
        for y in -40...(-20) {
            for x in -200...(-170) where (x + y) % 2 == 0 {
                sim.setMotionState(heldMotion, at: p(x, y))
            }
        }
        return sim
    }

    func testMergedStrokesLeaveTheSameFullStateAsOneByOne() throws {
        let strokes = [
            PaintStroke(from: p(-90, -70), to: p(-50, -58), radius: 6, material: .sand),
            PaintStroke(from: p(-50, -58), to: p(-70, -50), radius: 6, material: .sand),
            PaintStroke(from: p(-70, -50), to: p(-64, -64), radius: 6, material: .sand),
            PaintStroke(from: p(-64, -64), to: p(-40, -80), radius: 6, material: .sand),
            PaintStroke(from: p(-198, -38), to: p(-172, -22), radius: 4, material: .solid),
            PaintStroke(from: p(-172, -22), to: p(-198, -22), radius: 4, material: .solid),
            PaintStroke(from: p(-198, -22), to: p(-185, -30), radius: 4, material: .solid),
        ]
        var merged = dynamicScene()
        var oneByOne = dynamicScene()
        for (index, stroke) in strokes.enumerated() {
            try merged.enqueuePaintStroke(stroke, tick: 1)
            try oneByOne.enqueuePaintStroke(PaintStroke(from: stroke.from, to: stroke.to, radius: stroke.radius,
                                                        material: stroke.material,
                                                        clip: index % 2 == 0 ? nil : everywhere), tick: 1)
        }
        try merged.advance()
        try oneByOne.advance()
        XCTAssertEqual(merged.snapshot.digest, oneByOne.snapshot.digest)

        let zones = [CellRect(minX: -148, minY: -108, maxX: 18, maxY: -37),
                     CellRect(minX: -209, minY: -49, maxX: -161, maxY: -11)]
        var firstMotionMismatch: CellPosition?
        for zone in zones {
            for y in zone.minY...zone.maxY {
                for x in zone.minX...zone.maxX where firstMotionMismatch == nil {
                    if try merged.motionState(at: p(x, y)) != oneByOne.motionState(at: p(x, y)) {
                        firstMotionMismatch = p(x, y)
                    }
                }
            }
        }
        XCTAssertNil(firstMotionMismatch)
        for y in -40...(-20) {
            for x in -200...(-170) where (x + y) % 2 == 0 {
                XCTAssertEqual(try merged.motionState(at: p(x, y)), heldMotion, "merged \(x), \(y)")
                XCTAssertEqual(try oneByOne.motionState(at: p(x, y)), heldMotion, "one by one \(x), \(y)")
            }
        }

        for tick in 2...31 {
            try merged.advance()
            try oneByOne.advance()
            XCTAssertEqual(merged.snapshot.digest, oneByOne.snapshot.digest, "tick \(tick)")
        }
    }

    /// Rock over all of chunks (2, 1) and (3, 1) and over part of their
    /// neighbours (1, 1) and (4, 1).
    private func rockScene() -> Simulation {
        var sim = Simulation(seed: 1)
        fill(&sim, .solid, x: 64...300, y: 64...127)
        return sim
    }

    func testAMergedEraseFreesChunksLikeOneByOne() throws {
        var merged = rockScene()
        var oneByOne = rockScene()
        for (index, y) in [72, 96, 120].enumerated() {
            try merged.enqueuePaintStroke(PaintStroke(from: p(128, y), to: p(255, y), radius: 40, material: .empty),
                                          tick: 1)
            try oneByOne.enqueuePaintStroke(PaintStroke(from: p(128, y), to: p(255, y), radius: 40, material: .empty,
                                                        clip: index % 2 == 0 ? nil : everywhere), tick: 1)
        }
        try merged.advance()
        try oneByOne.advance()
        for sim in [merged, oneByOne] {
            let snapshot = sim.snapshot
            XCTAssertNil(snapshot.chunk(at: ChunkPosition(x: 2, y: 1)))
            XCTAssertNil(snapshot.chunk(at: ChunkPosition(x: 3, y: 1)))
            XCTAssertNotNil(snapshot.chunk(at: ChunkPosition(x: 1, y: 1)))
            XCTAssertNotNil(snapshot.chunk(at: ChunkPosition(x: 4, y: 1)))
        }
        XCTAssertEqual(merged.allocatedChunkCount, oneByOne.allocatedChunkCount)
        XCTAssertEqual(merged.snapshot.digest, oneByOne.snapshot.digest)
        for tick in 2...31 {
            try merged.advance()
            try oneByOne.advance()
            XCTAssertEqual(merged.snapshot.digest, oneByOne.snapshot.digest, "tick \(tick)")
        }
    }

    // MARK: Streamed world

    private let focus = CellPosition(x: 4_000, y: -3_000)

    private func streamedWorld() throws -> StreamedWorld {
        var world = try StreamedWorld(seed: DailyWorld.seed)
        _ = try world.recenter(on: focus)
        return world
    }

    func testStreamedMergedStrokesMatchOneByOneAndKeepTheirClip() throws {
        var merged = try streamedWorld()
        var oneByOne = try streamedWorld()
        var untouched = try streamedWorld()
        let region = try XCTUnwrap(merged.simulatedRegion)
        let edgeX = (region.x.upperBound + 1) * Simulation.chunkWidth
        let edgeY = (region.y.upperBound + 1) * Simulation.chunkWidth
        let strokes = [
            PaintStroke(from: focus, to: p(edgeX + 24, focus.y), radius: 6, material: .solid),
            PaintStroke(from: p(edgeX - 40, edgeY - 40), to: p(edgeX + 20, edgeY + 20), radius: 6, material: .solid),
            PaintStroke(from: focus, to: p(focus.x + 9 * 64 + 40, focus.y), radius: 6, material: .solid),
            PaintStroke(from: p(edgeX - 20, focus.y - 4), to: p(edgeX + 20, focus.y + 4), radius: 6, material: .solid),
        ]
        let outside = p(edgeX + 3, focus.y)
        XCTAssertTrue(merged.residentChunks.contains(ChunkPosition(cell: outside)))
        XCTAssertFalse(merged.residentChunks.contains(ChunkPosition(cell: strokes[2].to)))

        let farBody = CellRect(minX: focus.x - 3_000, minY: focus.y - 3_000, maxX: focus.x - 2_990, maxY: focus.y - 2_990)
        for (index, stroke) in strokes.enumerated() {
            try merged.enqueuePaintStroke(from: stroke.from, to: stroke.to, radius: stroke.radius,
                                          material: stroke.material, tick: merged.currentTick + 1)
            try oneByOne.enqueuePaintStroke(from: stroke.from, to: stroke.to, radius: stroke.radius,
                                            material: stroke.material, characterBody: index % 2 == 0 ? nil : farBody,
                                            tick: oneByOne.currentTick + 1)
        }
        _ = try merged.advance(focus: focus)
        _ = try oneByOne.advance(focus: focus)
        _ = try untouched.advance(focus: focus)

        XCTAssertNil(firstMaterialMismatch(merged.simulation, oneByOne.simulation, in: box(of: strokes, margin: 8)))
        XCTAssertEqual(merged.snapshot.digest, oneByOne.snapshot.digest)
        XCTAssertNotEqual(merged.snapshot.digest, untouched.snapshot.digest)
        XCTAssertEqual(merged.simulation.material(at: p(edgeX - 3, focus.y)), .solid)
        XCTAssertEqual(merged.simulation.material(at: outside), untouched.simulation.material(at: outside))
        XCTAssertEqual(oneByOne.simulation.material(at: outside), untouched.simulation.material(at: outside))

        for tick in 1...10 {
            _ = try merged.advance(focus: focus)
            _ = try oneByOne.advance(focus: focus)
            XCTAssertEqual(merged.snapshot.digest, oneByOne.snapshot.digest, "tick \(tick)")
        }
    }
}
