import Foundation
import SimulationCore
import XCTest

/// Records tick times of the paint tool's large brushes on this machine; asserts
/// no time limit. Run alone:
/// `NOIRPX_BRUSH_TIMING=1 swift test -c release --filter BrushTimingProbe`.
final class BrushTimingProbe: XCTestCase {
    private static let radii = [32, 64, 128]
    private static let samples = 5
    private static let width = 1024
    private static let height = 512
    private static let segmentLength = 32
    /// A clip no stroke here reaches; its only effect is to make neighbouring
    /// strokes differ in `clip`, so they are not `writesAlike`.
    private static let everywhere = ChunkRegion(x: -20_000...20_000, y: -20_000...20_000)

    func testBrushTickTimes() throws {
        guard ProcessInfo.processInfo.environment["NOIRPX_BRUSH_TIMING"] == "1" else {
            throw XCTSkip("timing probe; run with NOIRPX_BRUSH_TIMING=1")
        }
        printLoadAverage()
        print("brush-timing: milliseconds, median/max of \(Self.samples) samples")
        for radius in Self.radii {
            try measureBlast(radius: radius)
            try measureDab(radius: radius)
            try measureSegments(radius: radius)
        }
        printLoadAverage()
    }

    /// The machine's 1, 5 and 15 minute load averages, to judge whether other
    /// work disturbed a run.
    private func printLoadAverage() {
        var load = [Double](repeating: 0, count: 3)
        guard getloadavg(&load, 3) == 3 else {
            print("brush-timing: load average unavailable")
            return
        }
        print(String(format: "brush-timing: load average %.2f %.2f %.2f", load[0], load[1], load[2]))
    }

    /// A cave run holding `rock` and a floor under a player far enough right
    /// that no blast here reaches it.
    private func makeRun(rock: (x: Range<Int>, y: Range<Int>)?) throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for x in 0..<Self.width {
            for y in 0..<4 {
                cells[CellPosition(x: x, y: y)] = .solid
            }
        }
        if let rock {
            for y in rock.y {
                for x in rock.x {
                    cells[CellPosition(x: x, y: y)] = .solid
                }
            }
        }
        // The player's ledge keeps it above the band that completes a level,
        // which would stop the simulation.
        for x in 994..<1012 {
            for y in 4..<40 {
                cells[CellPosition(x: x, y: y)] = .solid
            }
        }
        return try CaveRun.authored(seed: 1, width: Self.width, height: Self.height, cells: cells,
                                    playerPosition: CellPosition(x: 1000, y: 40))
    }

    private func milliseconds(_ body: () throws -> Void) rethrows -> Double {
        let clock = ContinuousClock()
        let start = clock.now
        try body()
        let elapsed = (clock.now - start).components
        return Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15
    }

    private func report(_ name: String, radius: Int, _ values: [Double]) {
        let sorted = values.sorted()
        print(String(format: "brush-timing: r%d %@: %.2f / %.2f",
                     radius, name, sorted[sorted.count / 2], sorted[sorted.count - 1]))
    }

    private func measureBlast(radius: Int) throws {
        var idle: [Double] = []
        var blast: [Double] = []
        var after: [Double] = []
        for _ in 0..<Self.samples {
            var run = try makeRun(rock: (x: 20..<300, y: 116..<396))
            idle.append(try milliseconds { try run.advance(horizontal: 0, jump: false) })
            XCTAssertTrue(try run.enqueuePaintedBlast(center: CellPosition(x: 160, y: 256), radius: radius))
            blast.append(try milliseconds { try run.advance(horizontal: 0, jump: false) })
            var worst = 0.0
            for _ in 0..<60 {
                worst = max(worst, try milliseconds { try run.advance(horizontal: 0, jump: false) })
            }
            after.append(worst)
            XCTAssertEqual(run.outcome, .playing)
            XCTAssertFalse(run.isLevelComplete)
            XCTAssertNotEqual(try run.simulation.snapshot.material(at: CellPosition(x: 160, y: 256)), .solid)
        }
        report("idle tick before the blast", radius: radius, idle)
        report("blast tick in rock", radius: radius, blast)
        report("worst of the next 60 ticks", radius: radius, after)
    }

    private func measureDab(radius: Int) throws {
        let center = CellPosition(x: 400, y: 256)
        var dab: [Double] = []
        for _ in 0..<Self.samples {
            var run = try makeRun(rock: nil)
            dab.append(try milliseconds {
                try run.enqueuePaintStroke(from: center, to: center, radius: radius, material: .solid)
                try run.advance(horizontal: 0, jump: false)
            })
            XCTAssertEqual(try run.simulation.snapshot.material(at: center), .solid)
        }
        report("dab stroke tick", radius: radius, dab)
    }

    /// A rightward drag at a steady height, in segments of `segmentLength`.
    private func segment(_ index: Int) -> (from: CellPosition, to: CellPosition) {
        let startX = 200 + index * Self.segmentLength
        return (CellPosition(x: startX, y: 256), CellPosition(x: startX + Self.segmentLength, y: 256))
    }

    private func measureSegments(radius: Int) throws {
        var event: [Double] = []
        for _ in 0..<Self.samples {
            var run = try makeRun(rock: nil)
            let drag = segment(0)
            var rows: [BrushRow] = []
            event.append(try milliseconds {
                rows = BrushShape.strokeRows(from: drag.from, to: drag.to, radius: radius)
                try run.enqueuePaintStroke(from: drag.from, to: drag.to, radius: radius, material: .solid)
            })
            XCTAssertFalse(rows.isEmpty)
        }
        report("32-cell drag segment, strokeRows+enqueue", radius: radius, event)

        for count in [1, 4, 16] {
            var tick: [Double] = []
            for _ in 0..<Self.samples {
                var run = try makeRun(rock: nil)
                tick.append(try milliseconds {
                    for index in 0..<count {
                        let drag = segment(index)
                        try run.enqueuePaintStroke(from: drag.from, to: drag.to, radius: radius, material: .solid)
                    }
                    try run.advance(horizontal: 0, jump: false)
                })
                XCTAssertEqual(try run.simulation.snapshot.material(at: segment(count - 1).to), .solid)
            }
            report("tick with \(count) queued 32-cell segments", radius: radius, tick)

            // The "one by one" rows alternate `clip` between nil and `everywhere`,
            // so no two neighbours are `writesAlike` and every stroke is filled
            // alone, as before strokes were coalesced. They add a `clip.contains`
            // check to half the strokes, so they slightly overstate the old cost;
            // the true "before" is the run of the unchanged probe on the
            // `git archive 05e152af` baseline.
            var oneByOne: [Double] = []
            for _ in 0..<Self.samples {
                var run = try makeRun(rock: nil)
                oneByOne.append(try milliseconds {
                    for index in 0..<count {
                        let drag = segment(index)
                        try run.enqueuePaintStroke(from: drag.from, to: drag.to, radius: radius, material: .solid,
                                                   clip: index.isMultiple(of: 2) ? nil : Self.everywhere)
                    }
                    try run.advance(horizontal: 0, jump: false)
                })
                XCTAssertEqual(try run.simulation.snapshot.material(at: segment(count - 1).to), .solid)
            }
            report("tick with \(count) queued 32-cell segments, one by one", radius: radius, oneByOne)
        }
    }
}
