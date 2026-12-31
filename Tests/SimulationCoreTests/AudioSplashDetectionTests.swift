import XCTest
@testable import SimulationCore

/// Splash audio: which landings in a liquid play, where and how loud, what stays
/// silent, how splashes rank against other contacts, and that detection never
/// changes the simulated world.
final class AudioSplashDetectionTests: XCTestCase {
    private func p(_ x: Int, _ y: Int) -> CellPosition { .init(x: x, y: y) }

    private final class RecordingPlayback: AudioPlayback, @unchecked Sendable {
        private var _events: [AudioEvent] = []
        private let lock = NSLock()
        var events: [AudioEvent] {
            lock.lock()
            defer { lock.unlock() }
            return _events
        }
        func play(_ event: AudioEvent) {
            lock.lock()
            _events.append(event)
            lock.unlock()
        }
    }

    private struct Contact: Equatable, CustomStringConvertible {
        let tick: UInt64
        let material: Material
        let secondary: Material?
        let position: CellPosition
        let intensity: UInt8

        var description: String {
            "[\(tick): \(material)+\(secondary.map { "\($0)" } ?? "-") (\(position.x), \(position.y)) \(intensity)]"
        }

        /// The kind order events of one tick must keep: reaction, splash, burning.
        var rank: Int {
            if material == .fire && secondary == nil || secondary == .fire { return 2 }
            return material == .sand || material == .water ? 1 : 0
        }
    }

    private func contacts(_ playback: RecordingPlayback) -> [Contact] {
        playback.events.compactMap { event in
            guard case .materialContact(let material, let secondary, let position, let intensity, let tick) = event else {
                return nil
            }
            return Contact(tick: tick, material: material, secondary: secondary, position: position, intensity: intensity)
        }
    }

    private func sink(_ sim: inout Simulation) -> RecordingPlayback {
        let playback = RecordingPlayback()
        sim.audioPlayback = playback
        return playback
    }

    private func advance(_ sim: inout Simulation, ticks: Int, activeChunks: ChunkRegion? = nil,
                         characterPosition: CellPosition? = nil) throws {
        for _ in 0..<ticks {
            try sim.advance(activeChunks: activeChunks, characterPosition: characterPosition)
        }
    }

    private func fill(_ sim: inout Simulation, _ material: Material, x: ClosedRange<Int>, y: ClosedRange<Int>) {
        for cellY in y {
            for cellX in x {
                sim.set(material, at: p(cellX, cellY))
            }
        }
    }

    /// One water cell at (x, y + 1) in a one-cell shaft floored at row y, and
    /// `faller` above it with `gap` empty cells between them.
    private func splashCup(_ sim: inout Simulation, x: Int, y: Int, faller: Material, gap: Int) {
        fill(&sim, .solid, x: (x - 1)...(x + 1), y: y...y)
        fill(&sim, .solid, x: (x - 1)...(x - 1), y: (y + 1)...(y + 3))
        fill(&sim, .solid, x: (x + 1)...(x + 1), y: (y + 1)...(y + 3))
        sim.set(.water, at: p(x, y + 1))
        sim.set(faller, at: p(x, y + 2 + gap))
    }

    /// Solid walls at x - 1 and x + 1 on `rows`.
    private func shaftWalls(_ sim: inout Simulation, x: Int, rows: ClosedRange<Int>) {
        fill(&sim, .solid, x: (x - 1)...(x - 1), y: rows)
        fill(&sim, .solid, x: (x + 1)...(x + 1), y: rows)
    }

    private func splash(_ tick: UInt64, _ faller: Material, _ liquid: Material, _ position: CellPosition,
                        _ intensity: UInt8) -> Contact {
        Contact(tick: tick, material: faller, secondary: liquid, position: position, intensity: intensity)
    }

    // MARK: - Landings that play

    func testEachDropAboveTheThresholdSplashesExactlyOnce() throws {
        // (gap, tick, landing row above the water row, intensity)
        let sand: [(Int, UInt64, Int, UInt8)] = [
            (5, 5, 0, 128), (6, 5, 1, 128), (7, 6, 0, 128), (8, 6, 1, 128),
            (9, 7, 0, 128), (10, 7, 1, 128), (11, 8, 0, 128), (12, 8, 1, 128)
        ]
        let water: [(Int, UInt64, Int, UInt8)] = [
            (5, 5, 1, 128), (6, 5, 1, 128), (7, 6, 1, 160), (8, 6, 1, 160),
            (9, 6, 1, 160), (10, 7, 1, 192), (11, 7, 1, 192), (12, 7, 1, 192)
        ]
        for (faller, rows) in [(Material.sand, sand), (.water, water)] {
            for (gap, tick, offset, intensity) in rows {
                var sim = Simulation(seed: 1)
                splashCup(&sim, x: 4, y: 2, faller: faller, gap: gap)
                let playback = sink(&sim)
                try advance(&sim, ticks: 30)
                XCTAssertEqual(contacts(playback), [splash(tick, faller, .water, p(4, 3 + offset), intensity)],
                               "\(faller) gap \(gap)")
            }
        }
    }

    func testLandingAcrossBucketAndChunkEdgesAndAtNegativeCoordinates() throws {
        for (x, y) in [(4, 30), (4, 62), (-18, -20), (-64, -66), (0, -2)] {
            for (faller, offset) in [(Material.sand, 0), (.water, 1)] {
                var sim = Simulation(seed: 1)
                splashCup(&sim, x: x, y: y, faller: faller, gap: 5)
                let playback = sink(&sim)
                try advance(&sim, ticks: 30)
                XCTAssertEqual(contacts(playback), [splash(5, faller, .water, p(x, y + 1 + offset), 128)],
                               "\(faller) at (\(x), \(y))")
            }
        }
    }

    func testLaterCellOnRestingPuddleSplashes() throws {
        var sim = Simulation(seed: 1)
        sim.set(.solid, at: p(0, 0))
        shaftWalls(&sim, x: 0, rows: 0...12)
        sim.set(.water, at: p(0, 8))
        let playback = sink(&sim)
        try advance(&sim, ticks: 8)
        XCTAssertEqual(contacts(playback), [], "the first cell lands on solid")
        XCTAssertEqual(sim.material(at: p(0, 1)), .water)
        XCTAssertEqual(try sim.motionState(at: p(0, 1)), .zero)

        sim.set(.water, at: p(0, 9))
        try advance(&sim, ticks: 20)
        XCTAssertEqual(contacts(playback), [splash(14, .water, .water, p(0, 2), 160)])
    }

    /// The water cell the drop is about to hit has lava below it from the landing
    /// tick on: the lava acts first and turns that cell to steam, so only the
    /// reaction plays.
    func testDropOntoWaterThatLavaBoilsPlaysOnlyTheReaction() throws {
        for (gap, landingTick) in [(6, 5), (7, 6)] {
            var sim = Simulation(seed: 1)
            splashCup(&sim, x: 4, y: 4, faller: .water, gap: gap)
            sim.set(.solid, at: p(4, 3))
            let playback = sink(&sim)
            try advance(&sim, ticks: landingTick - 1)
            sim.set(.lava, at: p(4, 4), thermal: .lava(energyAboveHardening: ThermalCellState.waterBoilPrice))
            try advance(&sim, ticks: 30)
            XCTAssertEqual(contacts(playback), [splash(UInt64(landingTick), .lava, .water, p(4, 5), 200)], "gap \(gap)")
        }
    }

    /// Lava fills the empty cells around it with fire, so a drop never lands on it: at
    /// gap 6 the drop stops on that fire and reacts with it one tick later, at gap 7 it
    /// already lies next to the lava when the lava acts.
    func testDropOntoLavaPlaysAReactionAndNoSplash() throws {
        let expected: [(gap: Int, landingTick: Int, events: [Contact])] = [
            (6, 5, [splash(6, .fire, .water, p(4, 7), 150)]),
            (7, 6, [splash(6, .lava, .water, p(4, 6), 200)])
        ]
        for (gap, landingTick, events) in expected {
            var sim = Simulation(seed: 1)
            splashCup(&sim, x: 4, y: 4, faller: .water, gap: gap)
            let playback = sink(&sim)
            try advance(&sim, ticks: landingTick - 1)
            sim.set(.lava, at: p(4, 5))
            try advance(&sim, ticks: 2)
            XCTAssertEqual(contacts(playback), events, "gap \(gap)")
        }
    }

    // MARK: - Silence

    func testDropsBelowTheThresholdEmitNothing() throws {
        for faller in [Material.sand, .water] {
            for gap in 1...4 {
                var sim = Simulation(seed: 1)
                splashCup(&sim, x: 4, y: 2, faller: faller, gap: gap)
                let playback = sink(&sim)
                try advance(&sim, ticks: 30)
                XCTAssertEqual(contacts(playback), [], "\(faller) gap \(gap)")
            }
        }
    }

    func testLandingOnSolidOrSandEmitsNothing() throws {
        for faller in [Material.sand, .water] {
            for ground in [Material.solid, .sand] {
                var sim = Simulation(seed: 1)
                splashCup(&sim, x: 4, y: 2, faller: faller, gap: 10)
                sim.set(ground, at: p(4, 3))
                let playback = sink(&sim)
                try advance(&sim, ticks: 30)
                XCTAssertEqual(contacts(playback), [], "\(faller) on \(ground)")
                XCTAssertEqual(sim.material(at: p(4, 4)), faller)
            }
        }
    }

    func testRestingPoolEmitsNothingOver600Ticks() throws {
        var sim = Simulation(seed: 1)
        fill(&sim, .solid, x: 0...15, y: 0...0)
        fill(&sim, .solid, x: 0...0, y: 1...6)
        fill(&sim, .solid, x: 15...15, y: 1...6)
        fill(&sim, .water, x: 1...14, y: 1...4)
        let playback = sink(&sim)
        try advance(&sim, ticks: 600)

        XCTAssertEqual(contacts(playback), [])
    }

    func testLevellingWaterEmitsNothing() throws {
        var sim = Simulation(seed: 1)
        fill(&sim, .solid, x: 0...20, y: 0...0)
        fill(&sim, .solid, x: 0...0, y: 1...8)
        fill(&sim, .solid, x: 20...20, y: 1...8)
        fill(&sim, .water, x: 9...11, y: 1...5)
        let playback = sink(&sim)
        try advance(&sim, ticks: 120)

        XCTAssertEqual(contacts(playback), [])
        XCTAssertEqual(sim.material(at: p(10, 5)), .empty, "the block should have levelled")
    }

    func testLandingOnAFrozenChunkEmitsNothing() throws {
        for (activeChunks, expected) in [
            (nil, [splash(5, .sand, .water, p(4, -1), 128)]),
            (ChunkRegion(x: 0...0, y: 0...0), [])
        ] as [(ChunkRegion?, [Contact])] {
            var sim = Simulation(seed: 1)
            splashCup(&sim, x: 4, y: -2, faller: .sand, gap: 5)
            let playback = sink(&sim)
            try advance(&sim, ticks: 30, activeChunks: activeChunks)
            XCTAssertEqual(contacts(playback), expected)
        }
    }

    /// Pours into the shaft at (0, spoutY) whenever that cell is free, up to and
    /// including the tick the cell at (0, restY) comes to rest. False if none does.
    private func pourUntilFirstCellRests(_ sim: inout Simulation, spoutY: Int, restY: Int,
                                         activeChunks: ChunkRegion?) throws -> Bool {
        for _ in 0..<20 {
            if sim.material(at: p(0, spoutY)) == .empty { sim.set(.water, at: p(0, spoutY)) }
            try sim.advance(activeChunks: activeChunks)
            if sim.material(at: p(0, restY)) == .water, try sim.motionState(at: p(0, restY)) == .zero {
                return true
            }
        }
        return false
    }

    func testPouringUntilTheFirstCellRestsOnSolidStaysSilent() throws {
        for height in 5...12 {
            var sim = Simulation(seed: 1)
            sim.set(.solid, at: p(0, 0))
            shaftWalls(&sim, x: 0, rows: 0...16)
            let playback = sink(&sim)
            XCTAssertTrue(try pourUntilFirstCellRests(&sim, spoutY: 1 + height, restY: 1, activeChunks: nil),
                          "height \(height)")
            XCTAssertEqual(contacts(playback), [], "height \(height)")
        }
    }

    /// Both water cells are fast and both stop in place on this tick, the lower one
    /// first, so the upper one hits water that is already at rest and supported.
    /// Alone, the upper stop splashes.
    func testUpperCellStoppingOnACellThatStoppedInPlaceIsSilent() throws {
        let fast = MaterialMotionState(velocityYQ8: -SplashDetection.impactSpeedThresholdQ8)
        for isLowerFalling in [true, false] {
            var sim = Simulation(seed: 1)
            sim.set(.solid, at: p(0, 0))
            shaftWalls(&sim, x: 0, rows: 0...3)
            fill(&sim, .water, x: 0...0, y: 1...2)
            if isLowerFalling { sim.setMotionState(fast, at: p(0, 1)) }
            sim.setMotionState(fast, at: p(0, 2))
            let playback = sink(&sim)
            try sim.advance()

            for y in [1, 2] {
                XCTAssertEqual(sim.material(at: p(0, y)), .water, "row \(y)")
                XCTAssertEqual(try sim.motionState(at: p(0, y)), .zero, "row \(y)")
            }
            XCTAssertEqual(contacts(playback), isLowerFalling ? [] : [splash(1, .water, .water, p(0, 2), 128)],
                           "lower falling \(isLowerFalling)")
        }
    }

    func testPouringUntilTheFirstCellRestsOnAFrozenEdgeStaysSilent() throws {
        for height in 5...12 {
            var sim = Simulation(seed: 1)
            shaftWalls(&sim, x: 0, rows: 0...16)
            let playback = sink(&sim)
            XCTAssertTrue(try pourUntilFirstCellRests(&sim, spoutY: height, restY: 0,
                                                      activeChunks: ChunkRegion(x: -1...0, y: 0...0)),
                          "height \(height)")
            XCTAssertEqual(contacts(playback), [], "height \(height)")
        }
    }

    /// The pool, columns 5 to 7, appears on the landing tick, before magic liquid
    /// has changed much of its floor. Acid eats only in columns that are a multiple
    /// of 4, so it lies still there.
    func testFastSandSplashesOnEveryLiquidButLava() throws {
        for liquid in [Material.oil, .blood, .slime, .acid, .magicLiquid] {
            let events = try sandIntoPool(of: liquid, x: 6, gap: 6)
            XCTAssertEqual(events.filter { $0.material == .sand }, [splash(5, .sand, liquid, p(6, 5), 128)],
                           "\(liquid): \(events)")
        }
    }

    /// In a column where acid eats, sand that already touches the surface when the
    /// tick starts is gone before its own turn.
    func testSandThatAcidEatsFirstPlaysOnlyTheReaction() throws {
        let events = try sandIntoPool(of: .acid, x: 4, gap: 5)
        XCTAssertTrue(events.contains(splash(5, .acid, .sand, p(4, 5), 180)), "\(events)")
        XCTAssertFalse(events.contains { $0.material == .sand }, "\(events)")
    }

    private func sandIntoPool(of liquid: Material, x: Int, gap: Int) throws -> [Contact] {
        var sim = Simulation(seed: 1)
        fill(&sim, .solid, x: (x - 2)...(x + 2), y: 0...2)
        fill(&sim, .solid, x: (x - 2)...(x - 2), y: 3...6)
        fill(&sim, .solid, x: (x + 2)...(x + 2), y: 3...6)
        sim.set(.sand, at: p(x, 5 + gap))
        let playback = sink(&sim)
        try advance(&sim, ticks: 4)
        fill(&sim, liquid, x: (x - 1)...(x + 1), y: 3...4)
        try sim.advance()
        return contacts(playback)
    }

    /// Slime blocks sand without being displaced, so the sand slides off it. Walled
    /// in, the same landing plays.
    func testFastSandLeavingDiagonallyIsSilent() throws {
        for isWalled in [false, true] {
            var sim = Simulation(seed: 1)
            fill(&sim, .solid, x: 2...6, y: 2...2)
            if isWalled { shaftWalls(&sim, x: 4, rows: 3...5) }
            sim.set(.sand, at: p(4, 9))
            let playback = sink(&sim)
            try advance(&sim, ticks: 4)
            XCTAssertEqual(sim.material(at: p(4, 4)), .sand)
            XCTAssertEqual(try sim.motionState(at: p(4, 4)).velocityYQ8, -SplashDetection.impactSpeedThresholdQ8)
            sim.set(.slime, at: p(4, 3))
            try sim.advance()

            XCTAssertEqual(contacts(playback), isWalled ? [splash(5, .sand, .slime, p(4, 4), 128)] : [])
            XCTAssertEqual([3, 5].contains { sim.material(at: p($0, 3)) == .sand }, !isWalled)
        }
    }

    // MARK: - One impact, one event

    func testBodyAcrossBucketEdgeEmitsOncePerTick() throws {
        for columns in [7...7, 6...8] {
            var sim = Simulation(seed: 1)
            fill(&sim, .solid, x: 0...15, y: 12...12)
            fill(&sim, .solid, x: 0...0, y: 13...34)
            fill(&sim, .solid, x: 15...15, y: 13...34)
            fill(&sim, .water, x: 1...14, y: 13...15)
            fill(&sim, .water, x: columns, y: 24...31)
            let playback = sink(&sim)
            try advance(&sim, ticks: 60)

            let ticks = contacts(playback).map(\.tick)
            XCTAssertFalse(ticks.isEmpty)
            XCTAssertEqual(Set(ticks).count, ticks.count, "columns \(columns): \(contacts(playback))")
        }
    }

    /// Two stacked cells stop in a dry shaft on the tick a cell stops on a pool of
    /// the same bucket. The upper one hits water that itself stopped in place and
    /// acts first, yet it is rejected after the pass, so it never holds the group.
    func testRejectedSplashDoesNotDisplaceRealOne() throws {
        let fast = MaterialMotionState(velocityYQ8: -SplashDetection.impactSpeedThresholdQ8)
        var sim = Simulation(seed: 1)
        sim.set(.solid, at: p(2, 1))
        shaftWalls(&sim, x: 2, rows: 1...5)
        fill(&sim, .water, x: 2...2, y: 2...3)
        splashCup(&sim, x: 8, y: 2, faller: .water, gap: 0)
        for position in [p(2, 2), p(2, 3), p(8, 4)] {
            sim.setMotionState(fast, at: position)
        }
        let playback = sink(&sim)
        try sim.advance()

        XCTAssertEqual(ContactBucket(containing: p(2, 3)), ContactBucket(containing: p(8, 4)))
        XCTAssertEqual(contacts(playback), [splash(1, .water, .water, p(8, 4), 128)])
    }

    // MARK: - Ranking and the per-tick cap

    func testReactionsThenNearestSplashesFillTheCapAheadOfBurning() throws {
        var sim = Simulation(seed: 1)
        for index in 0..<20 {
            splashCup(&sim, x: 16 * index + 4, y: 2, faller: .sand, gap: 5)
        }
        let character = p(16 * 10 + 8, 8)
        let playback = sink(&sim)
        try advance(&sim, ticks: 4, characterPosition: character)
        XCTAssertEqual(contacts(playback), [])

        let reactionX = 16 * 30 + 4
        fill(&sim, .solid, x: (reactionX - 1)...(reactionX + 2), y: 3...3)
        sim.set(.solid, at: p(reactionX - 1, 4))
        sim.set(.solid, at: p(reactionX + 2, 4))
        sim.set(.lava, at: p(reactionX, 4))
        sim.set(.water, at: p(reactionX + 1, 4))
        sim.set(.pitch, at: p(16 * 10 + 12, 8), thermal: ThermalCellState(ignitionUnits: 200, isBurning: true))
        try sim.advance(characterPosition: character)

        let nearestFirst = [10, 9, 11, 8, 12, 7, 13, 6, 14, 5, 15, 4, 16, 3, 17]
        XCTAssertEqual(contacts(playback),
                       [splash(5, .lava, .water, p(reactionX + 1, 4), 200)]
                           + nearestFirst.map { splash(5, .sand, .water, p(16 * $0 + 4, 3), 128) })
        XCTAssertEqual(contacts(playback).count, MaterialContact.eventCap)
    }

    func testSplashPlaysBeforeANearerBurningEvent() throws {
        var sim = Simulation(seed: 1)
        splashCup(&sim, x: 4, y: 2, faller: .sand, gap: 5)
        let character = p(16 * 5 + 8, 8)
        let playback = sink(&sim)
        try advance(&sim, ticks: 4, characterPosition: character)
        sim.set(.pitch, at: character, thermal: ThermalCellState(ignitionUnits: 200, isBurning: true))
        try sim.advance(characterPosition: character)

        XCTAssertEqual(contacts(playback), [
            splash(5, .sand, .water, p(4, 3), 128),
            splash(5, .pitch, .fire, character, MaterialContact.sustainedFireIntensity)
        ])
    }

    func testContinuousPourKeepsTheCapAndTheKindOrder() throws {
        var sim = Simulation(seed: 1)
        for index in 0..<20 {
            let left = 16 * index
            fill(&sim, .solid, x: left...(left + 15), y: 1...1)
            fill(&sim, .solid, x: left...left, y: 2...14)
            fill(&sim, .solid, x: (left + 15)...(left + 15), y: 2...14)
            fill(&sim, .water, x: (left + 1)...(left + 14), y: 2...3)
            sim.set(.pitch, at: p(left + 8, 40), thermal: ThermalCellState(ignitionUnits: 200, isBurning: true))
        }
        let playback = sink(&sim)
        for tick in 0..<120 {
            if tick % 4 == 0 {
                for index in 0..<20 { sim.set(.water, at: p(16 * index + 8, 12)) }
            }
            try sim.advance()
        }

        let byTick = Dictionary(grouping: contacts(playback), by: \.tick)
        for (tick, events) in byTick {
            XCTAssertLessThanOrEqual(events.count, MaterialContact.eventCap, "tick \(tick)")
            XCTAssertEqual(events.map(\.rank), events.map(\.rank).sorted(), "tick \(tick)")
        }
        XCTAssertTrue(byTick.values.contains { $0.count == MaterialContact.eventCap && $0.allSatisfy { $0.rank == 1 } })
        XCTAssertTrue(byTick.values.contains { $0.contains { $0.rank == 2 } })
    }

    // MARK: - Determinism and the cost without a sink

    /// Sand and water blocks falling into a water pool.
    private func pourScene() -> Simulation {
        var sim = Simulation(seed: 7)
        fill(&sim, .solid, x: -20...20, y: 0...0)
        fill(&sim, .solid, x: -20...(-20), y: 1...10)
        fill(&sim, .solid, x: 20...20, y: 1...10)
        fill(&sim, .water, x: -19...19, y: 1...3)
        fill(&sim, .sand, x: -12...(-6), y: 14...18)
        fill(&sim, .water, x: 5...11, y: 20...26)
        return sim
    }

    func testSameSeedGivesSameSplashSequence() throws {
        var first = pourScene()
        var second = pourScene()
        let firstPlayback = sink(&first)
        let secondPlayback = sink(&second)
        try advance(&first, ticks: 120)
        try advance(&second, ticks: 120)

        XCTAssertEqual(Set(contacts(firstPlayback).map(\.material)), [.sand, .water])
        XCTAssertEqual(contacts(firstPlayback), contacts(secondPlayback))
    }

    func testDigestsAreEqualAndNoBufferIsAllocatedWithoutSink() throws {
        var withSink = pourScene()
        var withoutSink = pourScene()
        let playback = sink(&withSink)
        for tick in 1...120 {
            try withSink.advance()
            try withoutSink.advance()
            XCTAssertEqual(withSink.snapshot.digest, withoutSink.snapshot.digest, "tick \(tick)")
            XCTAssertTrue(withSink.splashCandidates.isEmpty)
            XCTAssertTrue(withSink.inPlaceStops.isEmpty)
        }
        XCTAssertFalse(contacts(playback).isEmpty)
        XCTAssertEqual(withoutSink.contactCandidateCapacity, 0)
        XCTAssertEqual(withoutSink.splashCandidates.capacity, 0)
        XCTAssertEqual(withoutSink.inPlaceStops.capacity, 0)
    }

    // MARK: - The pure rules

    private let falling = MaterialMotionState(velocityYQ8: -512, travelRemainderQ8: 0)

    private func verticalMove(to destination: CellPosition, from source: CellPosition,
                              motion: MaterialMotionState) -> MaterialAction {
        MaterialAction(verticalMove: MaterialVerticalMove(
            source: source, destination: destination, direction: -1, stepCount: source.y - destination.y,
            material: .sand, motion: motion, thermalState: .zero
        ))
    }

    func testFallStopOfEachActionShape() {
        let source = p(4, 10)
        let below = p(4, 9)
        func stop(_ action: MaterialAction, _ material: Material,
                  previousMotion: MaterialMotionState? = nil) -> FallStop? {
            SplashDetection.fallStop(of: action, material: material, source: source,
                                     previousMotion: previousMotion ?? falling)
        }
        func blocked(_ writes: [(CellPosition, Material)] = []) -> MaterialAction {
            MaterialAction(writes: writes, motionWrites: [(source, .zero)])
        }

        XCTAssertEqual(stop(verticalMove(to: p(4, 8), from: source, motion: .zero), .sand),
                       FallStop(position: p(4, 8), liquidCell: p(4, 7), isInPlace: false, canSplash: true))
        XCTAssertNil(stop(verticalMove(to: p(4, 8), from: source, motion: falling), .sand))

        for material in [Material.sand, .water] {
            XCTAssertEqual(stop(blocked(), material),
                           FallStop(position: source, liquidCell: below, isInPlace: true, canSplash: true))
            for aside in [p(3, 9), p(5, 9), p(3, 10), p(5, 10)] {
                XCTAssertEqual(stop(blocked([(source, .empty), (aside, material)]), material),
                               FallStop(position: source, liquidCell: below, isInPlace: false,
                                        canSplash: material == .water))
            }
            XCTAssertNil(stop(blocked(), material, previousMotion: .zero))
            XCTAssertNil(stop(MaterialAction(), material))
            // A turn too slow for a whole step only accelerates the cell.
            XCTAssertNil(stop(MaterialAction(motionWrites: [(source, MaterialMotionState(velocityYQ8: -128))]), material))
        }

        // Sinking swaps with the liquid below, which can come back up into the source.
        XCTAssertEqual(stop(blocked([(source, .empty), (below, .sand), (source, .water)]), .sand),
                       FallStop(position: below, liquidCell: below, isInPlace: false, canSplash: true))
        XCTAssertEqual(stop(blocked([(source, .empty), (below, .water), (p(5, 9), .oil)]), .water),
                       FallStop(position: below, liquidCell: below, isInPlace: false, canSplash: true))
    }

    func testLiquidHitNeedsSpeedAndARestingLiquid() {
        let stop = FallStop(position: p(4, 10), liquidCell: p(4, 9), isInPlace: true, canSplash: true)
        func hit(speed: Int32 = 512, blocker: Material? = .water, motion: MaterialMotionState = .zero,
                 moved: Bool = false) -> Material? {
            SplashDetection.liquidHit(by: stop, speedQ8: speed, blocker: blocker,
                                      blockerMotion: motion, blockerMoved: moved)
        }

        XCTAssertEqual(SplashDetection.impactSpeedThresholdQ8, 512)
        XCTAssertNil(hit(speed: 511))
        XCTAssertNil(hit(blocker: nil))
        XCTAssertNil(hit(motion: MaterialMotionState(velocityYQ8: -128)))
        XCTAssertNil(hit(moved: true))
        for material in Material.allCases {
            XCTAssertEqual(hit(blocker: material), material.isLiquid ? material : nil, "\(material)")
        }

        let leaving = FallStop(position: p(4, 10), liquidCell: p(4, 9), isInPlace: false, canSplash: false)
        XCTAssertNil(SplashDetection.liquidHit(by: leaving, speedQ8: 768, blocker: .water,
                                               blockerMotion: .zero, blockerMoved: false))
    }

    func testOnlySandAndWaterAreFallers() {
        XCTAssertEqual(Material.allCases.filter(SplashDetection.isFaller), [.sand, .water])
    }

    func testIntensityGrowsWithSpeedAndClamps() {
        XCTAssertEqual([512, 640, 768, 4000].map { SplashDetection.intensity(speedQ8: $0) }, [128, 160, 192, 255])
    }

    func testSplashSupport() {
        var sim = Simulation(seed: 1)
        // Water on a floor, over a gap, over gas, and over sand on a floor.
        sim.set(.solid, at: p(1, 1))
        fill(&sim, .water, x: 1...1, y: 2...4)
        fill(&sim, .water, x: 3...3, y: 2...4)
        sim.set(.solid, at: p(5, 1))
        sim.set(.steam, at: p(5, 2))
        sim.set(.water, at: p(5, 3))
        sim.set(.solid, at: p(7, 1))
        sim.set(.sand, at: p(7, 2))
        sim.set(.water, at: p(7, 3))
        XCTAssertTrue(sim.isSplashSupported(p(1, 4), activeChunks: nil))
        XCTAssertFalse(sim.isSplashSupported(p(3, 4), activeChunks: nil))
        XCTAssertFalse(sim.isSplashSupported(p(5, 3), activeChunks: nil))
        XCTAssertTrue(sim.isSplashSupported(p(7, 3), activeChunks: nil))
        XCTAssertFalse(sim.isSplashSupported(p(9, 4), activeChunks: nil), "the liquid is gone")

        // Water down to the chunk edge: a frozen chunk below holds it, an empty active one does not.
        fill(&sim, .water, x: 11...11, y: 0...2)
        XCTAssertTrue(sim.isSplashSupported(p(11, 2), activeChunks: ChunkRegion(x: 0...0, y: 0...0)))
        XCTAssertFalse(sim.isSplashSupported(p(11, 2), activeChunks: ChunkRegion(x: 0...0, y: -1...0)))
        XCTAssertFalse(sim.isSplashSupported(p(11, 2), activeChunks: nil))

        // Negative rows across the chunk edge at -64.
        sim.set(.solid, at: p(-3, -67))
        fill(&sim, .water, x: -3...(-3), y: -66...(-62))
        fill(&sim, .water, x: -5...(-5), y: -66...(-62))
        XCTAssertTrue(sim.isSplashSupported(p(-3, -62), activeChunks: nil))
        XCTAssertFalse(sim.isSplashSupported(p(-5, -62), activeChunks: nil))

        let bottom = Simulation.coordinateBounds.lowerBound
        fill(&sim, .water, x: 0...0, y: bottom...(bottom + 1))
        XCTAssertTrue(sim.isSplashSupported(p(0, bottom + 1), activeChunks: nil))
    }

    func testSplashSupportDepthLimit() {
        XCTAssertEqual(SplashDetection.supportDepthLimit, 64)
        for (depth, isSupported) in [(63, false), (64, true), (65, true)] {
            var sim = Simulation(seed: 1)
            fill(&sim, .water, x: 0...0, y: (101 - depth)...100)
            XCTAssertEqual(sim.isSplashSupported(p(0, 100), activeChunks: nil), isSupported, "depth \(depth)")
        }
    }
}
