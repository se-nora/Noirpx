import XCTest
@testable import SimulationCore
@testable import Noirpx

private struct MapProvider: WorldProvider {
    let cells: [CellPosition: Material]

    func material(at position: CellPosition) -> Material? {
        cells[position]
    }
}

private final class CountingProvider: WorldProvider, @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var calls: Int { lock.withLock { count } }

    func material(at position: CellPosition) -> Material? {
        lock.withLock { count += 1 }
        return .solid
    }
}

// Reads engine state from inside the walk, which would deadlock if `play` held
// an engine lock while calling the provider.
private final class ReentrantProvider: WorldProvider, @unchecked Sendable {
    weak var engine: AudioEngine?
    private let lock = NSLock()
    private var count = 0

    var calls: Int { lock.withLock { count } }

    func material(at position: CellPosition) -> Material? {
        lock.withLock { count += 1 }
        _ = engine?.listenerPosition
        _ = engine?.worldProvider
        _ = engine?.pendingCount
        return nil
    }
}

final class AudioEngineOcclusionTests: XCTestCase {

    // MARK: - Helpers

    private func cell(_ x: Int, _ y: Int) -> CellPosition {
        CellPosition(x: x, y: y)
    }

    private func walk(from eventPos: CellPosition, to listenerPos: CellPosition,
                      solid: Set<CellPosition>) -> Float {
        SpatialAudio.occlusionGain(eventPos: eventPos, listenerPos: listenerPos) {
            solid.contains($0) ? .solid : .empty
        }
    }

    private func walkAllSolid(from eventPos: CellPosition, to listenerPos: CellPosition) -> Float {
        SpatialAudio.occlusionGain(eventPos: eventPos, listenerPos: listenerPos) { _ in .solid }
    }

    private func makeEngine() -> AudioEngine {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .skipped)
        engine.setDrainEnabled(false)
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)
        engine.listenerPosition = cell(0, 0)
        return engine
    }

    private func explosion(_ x: Int, _ y: Int, tick: UInt64 = 1) -> AudioEvent {
        .explosion(center: cell(x, y), power: 50, velocity: nil, tick: tick)
    }

    /// Asserts the gain for the first 0...3 of `occluders` between the two cells.
    private func assertHalvingPerOccluder(listener: CellPosition, event: CellPosition,
                                          occluders: [CellPosition],
                                          file: StaticString = #filePath, line: UInt = #line) {
        let expected: [Float] = [1, 0.5, 0.25, 0.125]
        for (count, gain) in expected.enumerated() {
            XCTAssertEqual(walk(from: event, to: listener, solid: Set(occluders.prefix(count))), gain,
                           accuracy: 0.0001, "\(count) occluders", file: file, line: line)
        }
    }

    // MARK: - Occluding set

    func testOccludingSetIsRigidWallsAndGold() {
        XCTAssertEqual(Set(Material.allCases.filter(SpatialAudio.occludesAudio)),
                       [.solid, .sanctuaryWall, .crystal, .gold,
                        .sandstone, .denseRock, .volcanicRock, .wood, .metal, .glass])
        for material in [Material.sand, .pitch, .ice, .gunpowder, .topsoil, .permafrost, .coal] {
            XCTAssertFalse(SpatialAudio.occludesAudio(material), "\(material)")
        }
    }

    // MARK: - Ray walk

    func testHorizontalRayCounts() {
        assertHalvingPerOccluder(listener: cell(0, 0), event: cell(5, 0),
                                 occluders: [cell(1, 0), cell(2, 0), cell(3, 0)])
    }

    func testVerticalRayCounts() {
        assertHalvingPerOccluder(listener: cell(0, 0), event: cell(0, 5),
                                 occluders: [cell(0, 1), cell(0, 2), cell(0, 3)])
    }

    func testDiagonalRayCounts() {
        assertHalvingPerOccluder(listener: cell(0, 0), event: cell(5, 5),
                                 occluders: [cell(1, 1), cell(2, 2), cell(3, 3)])
    }

    func testDiagonalCornerSkipsSideCells() {
        let sides: Set<CellPosition> = [cell(1, 0), cell(0, 1), cell(2, 1), cell(1, 2)]
        XCTAssertEqual(walk(from: cell(5, 5), to: cell(0, 0), solid: sides), 1.0, accuracy: 0.0001)
    }

    func testEndCellsExcluded() {
        let ends: Set<CellPosition> = [cell(0, 0), cell(5, 0)]
        let withMiddle = ends.union([cell(2, 0)])
        XCTAssertEqual(walk(from: cell(0, 0), to: cell(5, 0), solid: ends), 1.0, accuracy: 0.0001)
        XCTAssertEqual(walk(from: cell(5, 0), to: cell(0, 0), solid: ends), 1.0, accuracy: 0.0001)
        XCTAssertEqual(walk(from: cell(0, 0), to: cell(5, 0), solid: withMiddle), 0.5, accuracy: 0.0001)
        XCTAssertEqual(walk(from: cell(5, 0), to: cell(0, 0), solid: withMiddle), 0.5, accuracy: 0.0001)
    }

    func testSameAndAdjacentCellsAreOpen() {
        let listener = cell(10, -10)
        for dy in -1...1 {
            for dx in -1...1 {
                let event = cell(listener.x + dx, listener.y + dy)
                XCTAssertEqual(walkAllSolid(from: event, to: listener), 1.0, "offset (\(dx), \(dy))")
            }
        }
    }

    func testSwappedArgumentsAreEqualOnShallowSlope() {
        let occluders: Set<CellPosition> = [cell(2, 1), cell(5, 2), cell(4, 1), cell(3, 2)]
        let path: Set<CellPosition> = [cell(1, 0), cell(1, 1), cell(2, 1), cell(3, 1),
                                       cell(4, 2), cell(5, 2), cell(6, 2), cell(6, 3)]
        for (solid, expected) in [(occluders, Float(0.25)), (path, Float(1.0 / 256.0))] {
            let forward = walk(from: cell(0, 0), to: cell(7, 3), solid: solid)
            let backward = walk(from: cell(7, 3), to: cell(0, 0), solid: solid)
            XCTAssertEqual(forward, expected, accuracy: 0.0001)
            XCTAssertEqual(forward.bitPattern, backward.bitPattern)
        }
    }

    func testNegativeCoordinates() {
        let occluders: Set<CellPosition> = [cell(-3, -1), cell(0, 0), cell(2, 1), cell(-1, 0), cell(0, -1)]
        XCTAssertEqual(walk(from: cell(-4, -2), to: cell(3, 1), solid: occluders), 0.125, accuracy: 0.0001)
        XCTAssertEqual(walk(from: cell(3, 1), to: cell(-4, -2), solid: occluders), 0.125, accuracy: 0.0001)
    }

    func testSilenceFloor() {
        XCTAssertEqual(walkAllSolid(from: cell(0, 0), to: cell(11, 0)), 1.0 / 1024.0)
        XCTAssertEqual(walkAllSolid(from: cell(0, 0), to: cell(12, 0)), 0)
        XCTAssertEqual(walkAllSolid(from: cell(0, 0), to: cell(13, 0)), 0)
    }

    func testUnknownCellsDoNotOcclude() {
        let unknown = SpatialAudio.occlusionGain(eventPos: cell(0, 0), listenerPos: cell(20, 7)) { _ in nil }
        XCTAssertEqual(unknown, 1.0, accuracy: 0.0001)
        let provider = MapProvider(cells: [:])
        let empty = SpatialAudio.occlusionGain(eventPos: cell(0, 0), listenerPos: cell(20, 7)) {
            provider.material(at: $0)
        }
        XCTAssertEqual(empty, 1.0, accuracy: 0.0001)
    }

    func testRepeatedCallsAreIdentical() {
        let occluders: Set<CellPosition> = [cell(2, 1), cell(5, 2), cell(4, 1), cell(3, 2)]
        let first = walk(from: cell(0, 0), to: cell(7, 3), solid: occluders)
        for _ in 0..<1000 {
            XCTAssertEqual(walk(from: cell(0, 0), to: cell(7, 3), solid: occluders).bitPattern, first.bitPattern)
        }
    }

    // MARK: - Engine

    func testEngineOcclusionMultipliesSpatialGain() {
        let engine = makeEngine()
        XCTAssertNil(engine.worldProvider)

        engine.play(explosion(5, 0, tick: 1))
        engine.worldProvider = MapProvider(cells: [cell(2, 0): .solid, cell(3, 0): .solid])
        engine.play(explosion(5, 0, tick: 2))

        let items = engine.pendingItems
        XCTAssertEqual(items.count, 2)
        guard items.count == 2 else { return }
        let expected = engine.router.effectiveVolume(for: .explosionLow)
            * SpatialAudio.mix(eventPos: cell(5, 0), listenerPos: cell(0, 0)).gain
        XCTAssertEqual(items[0].volume, expected, accuracy: 1e-6)
        XCTAssertEqual(items[1].volume, items[0].volume * 0.25, accuracy: 1e-6)
        XCTAssertEqual(items[0].pan, items[1].pan)
        XCTAssertGreaterThan(items[0].volume, 0)
    }

    func testProviderNotCalledWhenSilentOrNoListener() {
        let engine = makeEngine()
        let provider = CountingProvider()
        engine.worldProvider = provider

        engine.play(explosion(60, 0))
        engine.play(explosion(100, 0))
        XCTAssertEqual(provider.calls, 0, "silent by distance")

        engine.listenerPosition = nil
        engine.play(explosion(5, 0))
        XCTAssertEqual(provider.calls, 0, "no listener")

        engine.listenerPosition = cell(0, 0)
        engine.play(.ambientBed(biome: "cave", tick: 1))
        XCTAssertEqual(provider.calls, 0, "ambient bed")

        engine.play(explosion(5, 0, tick: 2))
        XCTAssertEqual(provider.calls, 4)
    }

    func testProviderMayReadEngineStateDuringWalk() {
        let baseline = makeEngine()
        baseline.play(explosion(5, 0))

        let engine = makeEngine()
        let provider = ReentrantProvider()
        provider.engine = engine
        engine.worldProvider = provider
        engine.play(explosion(5, 0))

        XCTAssertEqual(provider.calls, 4)
        XCTAssertEqual(engine.pendingCount, 1)
        XCTAssertEqual(engine.pendingItems.first?.volume, baseline.pendingItems.first?.volume)
        XCTAssertNotNil(engine.pendingItems.first)
    }
}
