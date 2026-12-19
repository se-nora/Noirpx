import XCTest
@testable import SimulationCore

final class PitchTests: XCTestCase {
    func p(_ x: Int, _ y: Int = 0) -> CellPosition { .init(x: x, y: y) }

    func testIdentifiersThresholdAndReplay() throws {
        XCTAssertEqual(Material.allCases.map(\.rawValue), Array(0...20))
        XCTAssertNotNil(Material(rawValue: 7))
        XCTAssertTrue(Material.pitch.blocksCharacter)
        func run() throws -> [UInt64] {
            var s = Simulation(seed: 42)
            for (material, position) in [(Material.fire, p(0)), (.pitch, p(1))] {
                try s.enqueue(.init(tick: 1, position: position, material: material))
            }
            var digests: [UInt64] = []
            for tick in 1...8 {
                try s.advance()
                let state = try s.snapshot.thermalState(at: p(1))
                if tick == 1 { XCTAssertEqual(state.heat, 0) }
                if tick == 2 { XCTAssertEqual(state.heat, 40); XCTAssertFalse(state.isBurning) }
                if tick == 3 { XCTAssertEqual(state.heat, 80); XCTAssertFalse(state.isBurning) }
                if tick == 4 { XCTAssertTrue(state.isBurning); XCTAssertEqual(state.burnElapsed, 0) }
                XCTAssertEqual(try s.snapshot.material(at: p(1)), .pitch)
                digests.append(s.snapshot.digest)
            }
            return digests
        }
        XCTAssertEqual(try run(), try run())
    }

    func testSingleFireSpreadsThroughBranchesAndBurnsOut() throws {
        var s = Simulation(seed: 1)
        let pitches = [p(0), p(1), p(2), p(1, 1), p(1, -1), p(3)]
        try s.enqueue(.init(tick: 1, position: p(-1), material: .fire))
        for position in pitches { try s.enqueue(.init(tick: 1, position: position, material: .pitch)) }
        var ignited = Set<CellPosition>()
        var digestAtEnd: UInt64 = 0
        for _ in 1...250 {
            try s.advance()
            for position in pitches where try s.snapshot.thermalState(at: position).isBurning {
                ignited.insert(position)
            }
            digestAtEnd = s.snapshot.digest
        }
        XCTAssertEqual(ignited, Set(pitches))
        for position in pitches { XCTAssertEqual(try s.snapshot.material(at: position), .empty) }
        XCTAssertEqual(try s.snapshot.material(at: p(-1)), .empty)
        XCTAssertNotEqual(digestAtEnd, 0)
    }

    func testOneNeighborPerTickAndIndependentHeat() throws {
        var s = Simulation(seed: 0)
        for (m, position) in [(Material.fire, p(0)), (.pitch, p(-1)), (.pitch, p(1)), (.pitch, p(0, 1))] {
            try s.enqueue(.init(tick: 1, position: position, material: m))
        }
        try s.advance()
        try s.advance()
        let states = try [p(-1), p(1), p(0, 1)].map { try s.snapshot.thermalState(at: $0) }
        XCTAssertEqual(states.filter { $0.heat == 40 }.count, 1)
        XCTAssertEqual(states.filter { $0.heat == 0 }.count, 2)
        for _ in 0..<20 { try s.advance() }
        for position in [p(-1), p(1), p(0, 1)] {
            XCTAssertTrue(try s.snapshot.thermalState(at: position).isBurning)
        }
    }

    func testQuenchAndSaturation() throws {
        let behavior = MaterialBehavior.forMaterial(.pitch)
        let saturated = behavior.heated(.init(heat: .max - 1), amount: 40)
        XCTAssertEqual(saturated.heat, .max)
        XCTAssertTrue(saturated.isBurning)
        var s = Simulation(seed: 1)
        try s.enqueue(.init(tick: 1, position: p(0), material: .pitch))
        try s.advance()
        try s.setThermalState(.init(heat: 120, isBurning: true, burnElapsed: 63), at: p(0))
        try s.enqueue(.init(tick: 2, position: p(0, 1), material: .water))
        try s.advance()
        XCTAssertEqual(try s.snapshot.material(at: p(0)), .pitch)
        // Pitch is extinguished but preserves burnElapsed
        let pitchThermal = try s.snapshot.thermalState(at: p(0))
        XCTAssertEqual(pitchThermal.heat, 0)
        XCTAssertFalse(pitchThermal.isBurning)
        XCTAssertEqual(pitchThermal.burnElapsed, 63)
        // Water becomes steam
        XCTAssertEqual(try s.snapshot.material(at: p(0, 1)), .steam)
        XCTAssertEqual(try s.snapshot.thermalState(at: p(0, 1)).heat, 200)
    }

    func testHeatingCreatesSteamAndExtinguishesPitch() throws {
        var s = Simulation(seed: 0)
        for (material, position) in [(Material.fire, p(0)), (.pitch, p(1))] {
            try s.enqueue(SimulationCommand(tick: 1, position: position, material: material))
        }
        for _ in 0..<2 { try s.advance() }
        XCTAssertEqual(try s.snapshot.thermalState(at: p(1)).heat, 40)
        try s.enqueue(SimulationCommand(tick: 3, position: p(1, 1), material: .water))
        try s.advance()
        XCTAssertEqual(try s.snapshot.material(at: p(1)), .pitch)
        // Water becomes steam
        XCTAssertEqual(try s.snapshot.material(at: p(1, 1)), .steam)
        XCTAssertEqual(try s.snapshot.material(at: p(2)), .empty)
        XCTAssertEqual(try s.snapshot.material(at: p(0)), .fire)
        // Pitch is extinguished, burnElapsed preserved (was 0)
        let pitchThermal = try s.snapshot.thermalState(at: p(1))
        XCTAssertEqual(pitchThermal.heat, 0)
        XCTAssertFalse(pitchThermal.isBurning)
        XCTAssertEqual(pitchThermal.burnElapsed, 0)
        // Steam has heat 200
        XCTAssertEqual(try s.snapshot.thermalState(at: p(1, 1)).heat, 200)
        try s.advance()
        // Pitch remains extinguished, continues heating from fire
        XCTAssertEqual(try s.snapshot.thermalState(at: p(1)).heat, 40)
        XCTAssertFalse(try s.snapshot.thermalState(at: p(1)).isBurning)
    }

    func testColdPitchCreatesSteamAndExtinguishesOnWaterContact() throws {
        var s = Simulation(seed: 0)
        try s.enqueue(.init(tick: 1, position: p(0), material: .fire))
        try s.enqueue(.init(tick: 1, position: p(1), material: .pitch))
        try s.advance()
        try s.enqueue(.init(tick: 2, position: p(1, 1), material: .water))
        try s.advance()
        // Pitch is extinguished (heat=0, not burning), burnElapsed preserved (0)
        let pitchThermal = try s.snapshot.thermalState(at: p(1))
        XCTAssertEqual(pitchThermal.heat, 0)
        XCTAssertFalse(pitchThermal.isBurning)
        XCTAssertEqual(pitchThermal.burnElapsed, 0)
        // Water becomes steam
        XCTAssertEqual(try s.snapshot.material(at: p(1, 1)), .steam)
        XCTAssertEqual(try s.snapshot.thermalState(at: p(1, 1)).heat, 200)
        XCTAssertEqual(try s.snapshot.material(at: p(0)), .fire)
    }

    func testHeatCreatesSteamAndExtinguishesOneTarget() throws {
        for source in [Material.fire, .pitch] {
            var s = Simulation(seed: 0)
            let frozen = ChunkRegion(x: 10...10, y: 10...10)
            for (material, position) in [(source, p(0)), (.pitch, p(1)), (.pitch, p(0, 1)),
                                         (.water, p(2)), (.water, p(1, 1)), (.solid, p(2, 1))] {
                try s.enqueue(.init(tick: 1, position: position, material: material))
            }
            try s.advance(activeChunks: frozen)
            if source == .pitch {
                try s.setThermalState(.init(heat: 100, isBurning: true, burnElapsed: 1), at: p(0))
            } else {
                try s.setThermalState(.init(fireElapsed: 1), at: p(0))
            }
            try s.setThermalState(.init(heat: 40), at: p(1))
            try s.advance()
            // First water (at p(1,1)) becomes steam, pitch at p(1) is extinguished
            let pitch1Thermal = try s.snapshot.thermalState(at: p(1))
            XCTAssertEqual(pitch1Thermal.heat, 0)
            XCTAssertFalse(pitch1Thermal.isBurning)
            // Second pitch at p(0,1) also extinguished
            let pitch2Thermal = try s.snapshot.thermalState(at: p(0, 1))
            XCTAssertEqual(pitch2Thermal.heat, 0)
            XCTAssertFalse(pitch2Thermal.isBurning)
            // Water at p(2) becomes steam (first in priority order)
            XCTAssertEqual(try s.snapshot.material(at: p(2)), .steam)
            XCTAssertEqual(try s.snapshot.thermalState(at: p(2)).heat, 200)
            // Water at p(1,1) remains water (only one water reacted)
            XCTAssertEqual(try s.snapshot.material(at: p(1, 1)), .water)
            XCTAssertEqual(try s.snapshot.material(at: p(0)), source)
        }
    }

    func testHeatCreatesSteamCannotSeeWaterAcrossFrozenBoundary() throws {
        var s = Simulation(seed: 0)
        for (material, position) in [(Material.fire, p(62)), (.pitch, p(63)), (.water, p(64))] {
            try s.enqueue(.init(tick: 1, position: position, material: material))
        }
        let active = ChunkRegion(x: 0...0, y: 0...0)
        try s.advance(activeChunks: active)
        try s.advance(activeChunks: active)
        XCTAssertEqual(try s.snapshot.thermalState(at: p(63)).heat, 40)
        XCTAssertEqual(try s.snapshot.material(at: p(64)), .water)
        try s.advance()
        // Pitch is extinguished, water becomes steam
        XCTAssertEqual(try s.snapshot.thermalState(at: p(63)).heat, 0)
        XCTAssertFalse(try s.snapshot.thermalState(at: p(63)).isBurning)
        XCTAssertEqual(try s.snapshot.material(at: p(64)), .steam)
        XCTAssertEqual(try s.snapshot.thermalState(at: p(64)).heat, 200)
    }

    func testQuenchedTargetCannotBeClaimedBySecondFlame() throws {
        var s = Simulation(seed: 0)
        for (material, position) in [(Material.fire, p(0)), (.pitch, p(1)), (.fire, p(2))] {
            try s.enqueue(SimulationCommand(tick: 1, position: position, material: material))
        }
        for _ in 0..<2 { try s.advance() }
        try s.enqueue(SimulationCommand(tick: 3, position: p(1, 1), material: .water))
        try s.advance()
        XCTAssertEqual(try s.snapshot.thermalState(at: p(1)), .zero)
        XCTAssertEqual(try s.snapshot.material(at: p(1, 1)), .steam)
        XCTAssertEqual(try s.snapshot.material(at: p(0)), .fire)
        XCTAssertEqual(try s.snapshot.material(at: p(2)), .fire)
    }

    func testHeatQuenchSeesWaterMovedEarlierInSameTick() throws {
        var s = Simulation(seed: 0)
        let positions: [(Material, CellPosition)] = [
            (.fire, p(15, 2)), (.pitch, p(16, 2)), (.water, p(17, 1)),
            (.solid, p(16, 0)), (.solid, p(17, 0)), (.solid, p(18, 1))
        ]
        for (material, position) in positions {
            try s.enqueue(SimulationCommand(tick: 1, position: position, material: material))
        }
        try s.advance(activeChunks: .init(x: 10...10, y: 10...10))
        try s.setThermalState(.init(fireElapsed: 1), at: p(15, 2))
        try s.setThermalState(.init(heat: 40), at: p(16, 2))
        try s.advance()
        XCTAssertEqual(try s.snapshot.material(at: p(17, 1)), .empty)
        XCTAssertEqual(try s.snapshot.material(at: p(16, 1)), .steam)
        XCTAssertEqual(try s.snapshot.thermalState(at: p(16, 2)), .zero)
    }

    func testMultipleSourcesConflictAndCoolingOrdering() throws {
        var s = Simulation(seed: 0)
        for (m, position) in [(Material.fire, p(-1)), (.pitch, p(0)), (.fire, p(1))] {
            try s.enqueue(.init(tick: 1, position: position, material: m))
        }
        try s.advance()
        try s.advance()
        XCTAssertEqual(try s.snapshot.thermalState(at: p(0)).heat, 40)
        XCTAssertEqual(try s.snapshot.thermalState(at: p(-1)).fireElapsed, 2)
        XCTAssertEqual(try s.snapshot.thermalState(at: p(1)).fireElapsed, 2)
        try s.advance()
        // The pitch and the fire at x 1 share tile 0 (phase 0); the fire at x -1
        // is in tile -1 (phase 1). The pitch cools 40 -> 39 on its own turn, the
        // fire at x 1 then heats it to 79 and marks it moved, so the fire at x -1
        // cannot heat it again this tick.
        XCTAssertEqual(try s.snapshot.thermalState(at: p(0)).heat, 79)
    }

    func testBurnedSourceWaitsAndTransfersOnlyAfterDelay() throws {
        var s = Simulation(seed: 0)
        let frozen = ChunkRegion(x: 10...10, y: 10...10)
        for (m, position) in [(Material.pitch, p(0)), (.pitch, p(1)), (.pitch, p(0, 1))] {
            try s.enqueue(.init(tick: 1, position: position, material: m))
        }
        try s.advance(activeChunks: frozen)
        try s.setThermalState(.init(heat: 100, isBurning: true), at: p(0))
        try s.advance()
        XCTAssertEqual(try s.snapshot.thermalState(at: p(1)).heat, 0)
        XCTAssertEqual(try s.snapshot.thermalState(at: p(0, 1)).heat, 0)
        try s.advance()
        let heats = try [p(1), p(0, 1)].map { try s.snapshot.thermalState(at: $0).heat }
        XCTAssertEqual(heats.sorted(), [0, 40])
    }

    func testFrozenBoundaryAndCooling() throws {
        var s = Simulation(seed: 0)
        try s.enqueue(.init(tick: 1, position: p(63), material: .fire))
        try s.enqueue(.init(tick: 1, position: p(64), material: .pitch))
        for _ in 0..<8 { try s.advance(activeChunks: .init(x: 0...0, y: 0...0)) }
        XCTAssertEqual(try s.snapshot.thermalState(at: p(64)), .zero)
        try s.advance()
        XCTAssertEqual(try s.snapshot.thermalState(at: p(64)).heat, 40)
        try s.enqueue(.init(tick: 10, position: p(63), material: .empty))
        try s.advance()
        XCTAssertEqual(try s.snapshot.thermalState(at: p(64)).heat, 39)
    }

    func testFireIgnitesPitchAcrossChunkEdgeInBothDirectionsAndBurnsOut() throws {
        for (fireX, pitchX) in [(63, 64), (64, 63)] {
            var s = Simulation(seed: 0)
            try s.enqueue(.init(tick: 1, position: p(fireX), material: .fire))
            try s.enqueue(.init(tick: 1, position: p(pitchX), material: .pitch))
            for _ in 0..<20 { try s.advance() }
            XCTAssertTrue(try s.snapshot.thermalState(at: p(pitchX)).isBurning, "fire at \(fireX)")
            XCTAssertLessThan(try s.snapshot.thermalState(at: p(pitchX)).burnElapsed, 20, "fire at \(fireX)")
            for _ in 0..<80 { try s.advance() }
            XCTAssertEqual(try s.snapshot.material(at: p(pitchX)), .empty, "fire at \(fireX)")
        }
    }

    func testBranchSpreadAcrossChunks() throws {
        var s = Simulation(seed: 2)
        let pitches = [p(63), p(64), p(65), p(64, 1), p(64, -1), p(66)]
        try s.enqueue(.init(tick: 1, position: p(62), material: .fire))
        for position in pitches { try s.enqueue(.init(tick: 1, position: position, material: .pitch)) }
        var ignited = Set<CellPosition>()
        for _ in 0..<250 {
            try s.advance()
            for position in pitches where try s.snapshot.thermalState(at: position).isBurning {
                ignited.insert(position)
            }
        }
        XCTAssertEqual(ignited, Set(pitches))
        for position in pitches { XCTAssertEqual(try s.snapshot.material(at: position), .empty) }
    }

    func testPulseStillTreatsPitchAsBlocking() {
        let obstacle = p(6, 2)
        let trace = BeaconRun.tracePulse(from: p(0), facing: 1) { $0 == obstacle ? .pitch : .empty }
        XCTAssertTrue(trace.cells.contains(obstacle))
        XCTAssertFalse(trace.cells.contains(p(7, 2)))
        XCTAssertTrue(trace.sand.isEmpty)
    }
}
