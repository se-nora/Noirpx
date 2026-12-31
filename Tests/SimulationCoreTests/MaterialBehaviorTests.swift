import XCTest
@testable import SimulationCore

final class MaterialBehaviorTests: XCTestCase {
    private let origin = CellPosition(x: 0, y: 0)

    func testSharedDispatchForEveryMaterial() {
        XCTAssertTrue(MaterialBehavior.forMaterial(.empty) is EmptyBehavior)
        XCTAssertTrue(MaterialBehavior.forMaterial(.solid) is SolidBehavior)
        XCTAssertTrue(MaterialBehavior.forMaterial(.pitch) is PitchBehavior)
        XCTAssertTrue(MaterialBehavior.forMaterial(.sand) is SandBehavior)
        XCTAssertTrue(MaterialBehavior.forMaterial(.water) is WaterBehavior)
        XCTAssertTrue(MaterialBehavior.forMaterial(.fire) is FireBehavior)
        XCTAssertTrue(MaterialBehavior.forMaterial(.oil) is OilBehavior)
        XCTAssertTrue(MaterialBehavior.forMaterial(.steam) is SteamBehavior)
        for material in Material.allCases {
            let behavior = MaterialBehavior.forMaterial(material)
            XCTAssertTrue(behavior === MaterialBehavior.forMaterial(material))
        }
        XCTAssertTrue(MaterialBehavior.forMaterial(.pitch).acts)
        XCTAssertTrue(MaterialBehavior.forMaterial(.sand).usesDirection)
        XCTAssertFalse(MaterialBehavior.forMaterial(.fire).usesDirection)
    }

    func testSandAndWaterProposeDifferentMovementAndDisplacement() {
        let origin = CellPosition(x: 0, y: 0)
        let below = CellPosition(x: 0, y: -1)
        let world: [CellPosition: Material] = [origin: .sand, below: .water]
        let material: (CellPosition) -> Material = { world[$0] ?? .empty }
        let sand = MaterialBehavior.forMaterial(.sand)
        let water = MaterialBehavior.forMaterial(.water)
        let sandTargets = sand.destinations(source: origin, direction: 1, canVisit: { _ in true }, material: material)
        let waterTargets = water.destinations(source: origin, direction: 1, canVisit: { _ in true }, material: material)
        XCTAssertEqual(sandTargets, [below, .init(x: 1, y: -1), .init(x: -1, y: -1)])
        XCTAssertEqual(waterTargets, [.init(x: 1, y: -1), .init(x: -1, y: -1),
                                      .init(x: 1, y: 0), .init(x: -1, y: 0)])
        let action = sand.resolve(source: origin, current: .sand, destinations: sandTargets,
                                  direction: 1, maximumY: 10, canVisit: { _ in true },
                                  material: material, moved: .empty)
        XCTAssertEqual(action.writes.map(\.0), [origin, below, .init(x: 1, y: -1)])
        XCTAssertEqual(action.writes.map(\.1), [.empty, .sand, .water])
        XCTAssertEqual(action.moved, [below, .init(x: 1, y: -1)])
    }

    func testReactionProposalsAndCommitUseDifferentWorldViews() {
        let left = CellPosition(x: -1, y: 0)
        let right = CellPosition(x: 1, y: 0)
        let above = CellPosition(x: 0, y: 1)
        let proposedWorld: [CellPosition: Material] = [left: .pitch, right: .water]
        let committedWorld: [CellPosition: Material] = [left: .pitch, above: .water]
        let fire = MaterialBehavior.forMaterial(.fire)
        let targets = fire.destinations(source: origin, direction: 0, canVisit: { _ in true },
                                        material: { proposedWorld[$0] ?? .empty })
        XCTAssertEqual(targets, [left, right])
        let action = fire.resolve(source: origin, current: .fire, destinations: targets, direction: 0,
                                  maximumY: 10, canVisit: { _ in true },
                                  material: { committedWorld[$0] ?? .empty }, moved: .empty, secondary: [],
                                  thermal: { $0 == self.origin ? .flame(fireElapsed: 0) : .zero })
        XCTAssertTrue(action.writes.isEmpty)
        XCTAssertEqual(action.thermalWrites.map(\.0), [origin])
        XCTAssertEqual(action.thermalWrites[0].1?.fireElapsed, 1)
    }

    func testBloodSlimeMixingConsumesBoth() {
        let source = CellPosition(x: 0, y: 0)
        let slime = CellPosition(x: 1, y: 0)
        let world: [CellPosition: Material] = [slime: .slime]
        let blood = MaterialBehavior.forMaterial(.blood)
        // direction == 1 and (source.x & 3) == 0 → reaction fires
        let action = blood.resolve(source: source, current: .blood, destinations: [],
                                   direction: 1, maximumY: 10, canVisit: { _ in true },
                                   material: { world[$0] ?? .empty }, moved: .empty,
                                   secondary: [], thermal: { _ in .zero })
        XCTAssertEqual(action.writes.map(\.1), [.empty, .empty])
        XCTAssertEqual(action.moved, [source, slime])
        XCTAssertEqual(action.thermalWrites.map(\.1), [nil, nil])
    }

    func testBloodSlimeNoSlimeNeighborNoReaction() {
        let source = CellPosition(x: 0, y: 0)
        let world: [CellPosition: Material] = [:]
        let blood = MaterialBehavior.forMaterial(.blood)
        let action = blood.resolve(source: source, current: .blood, destinations: [],
                                   direction: 1, maximumY: 10, canVisit: { _ in true },
                                   material: { world[$0] ?? .empty }, moved: .empty,
                                   secondary: [], thermal: { _ in .zero })
        XCTAssertTrue(action.writes.isEmpty)
    }

    func testBloodSlimeSymmetricReaction() {
        let source = CellPosition(x: 0, y: 0)
        let slime = CellPosition(x: 1, y: 0)
        let world: [CellPosition: Material] = [slime: .slime]
        let blood = MaterialBehavior.forMaterial(.blood)
        // Coordinate gate (source.x & 3) == 0 passes, reaction occurs for both directions
        let actionLeft = blood.resolve(source: source, current: .blood, destinations: [],
                                       direction: -1, maximumY: 10, canVisit: { _ in true },
                                       material: { world[$0] ?? .empty }, moved: .empty,
                                       secondary: [], thermal: { _ in .zero })
        let actionRight = blood.resolve(source: source, current: .blood, destinations: [],
                                        direction: 1, maximumY: 10, canVisit: { _ in true },
                                        material: { world[$0] ?? .empty }, moved: .empty,
                                        secondary: [], thermal: { _ in .zero })
        XCTAssertFalse(actionLeft.writes.isEmpty, "Blood-slime reaction should occur for direction -1")
        XCTAssertFalse(actionRight.writes.isEmpty, "Blood-slime reaction should occur for direction 1")
        let leftPositions = actionLeft.writes.map { $0.0 }.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        let rightPositions = actionRight.writes.map { $0.0 }.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        XCTAssertEqual(leftPositions, rightPositions)
    }

    func testBloodSlimeCoordinateGateBlocksReaction() {
        let source = CellPosition(x: 1, y: 0) // (source.x & 3) == 1, gate blocks
        let slime = CellPosition(x: 2, y: 0)
        let world: [CellPosition: Material] = [slime: .slime]
        let blood = MaterialBehavior.forMaterial(.blood)
        let action = blood.resolve(source: source, current: .blood, destinations: [],
                                   direction: 1, maximumY: 10, canVisit: { _ in true },
                                   material: { world[$0] ?? .empty }, moved: .empty,
                                   secondary: [], thermal: { _ in .zero })
        XCTAssertTrue(action.writes.isEmpty)
    }

    func testAcidDoesNotDissolveAcid() {
        let source = CellPosition(x: 0, y: 0)
        let otherAcid = CellPosition(x: 1, y: 0)
        let world: [CellPosition: Material] = [otherAcid: .acid]
        let acid = MaterialBehavior.forMaterial(.acid)
        let action = acid.resolve(source: source, current: .acid, destinations: [],
                                  direction: 1, maximumY: 10, canVisit: { _ in true },
                                  material: { world[$0] ?? .empty }, moved: .empty,
                                  secondary: [], thermal: { _ in .zero })
        XCTAssertTrue(action.writes.isEmpty)
        XCTAssertEqual(action.moved, [])
    }

    func testAcidDoesNotDissolveLiquids() {
        let source = CellPosition(x: 0, y: 0)
        let acid = MaterialBehavior.forMaterial(.acid)
        for liquid: Material in [.water, .oil, .blood, .slime, .magicLiquid] {
            let target = CellPosition(x: source.x + 1, y: source.y)
            let world: [CellPosition: Material] = [target: liquid]
            let action = acid.resolve(source: source, current: .acid, destinations: [],
                                      direction: 1, maximumY: 10, canVisit: { _ in true },
                                      material: { world[$0] ?? .empty }, moved: .empty,
                                      secondary: [], thermal: { _ in .zero })
            // Acid must not dissolve a liquid: no dissolve write pair [source, target] -> [empty, empty].
            // Liquid movement (super.resolve) may produce movement writes; only dissolution is forbidden.
            XCTAssertNotEqual(action.writes.map(\.1), [.empty, .empty], "Acid must not dissolve \(liquid)")
        }
    }

    func testCommitRechecksSideAndFirePrioritizesWater() {
        let sand = MaterialBehavior.forMaterial(.sand)
        let diagonal = CellPosition(x: 1, y: -1)
        let alternative = CellPosition(x: -1, y: -1)
        let blockedSide = CellPosition(x: 1, y: 0)
        // With powder behavior, diagonal is allowed even when side (1,0) is occupied.
        let movement = sand.resolve(source: origin, current: .sand, destinations: [diagonal, alternative],
                                    direction: 1, maximumY: 10, canVisit: { _ in true },
                                    material: { $0 == blockedSide ? .solid : .empty }, moved: .empty)
        XCTAssertEqual(movement.writes.map(\.0), [origin, diagonal])

        let pitch = CellPosition(x: -1, y: 0)
        let water = CellPosition(x: 1, y: 0)
        let fire = MaterialBehavior.forMaterial(.fire)
        let world: [CellPosition: Material] = [pitch: .pitch, water: .water]
        let action = fire.resolve(source: origin, current: .fire, destinations: [pitch, water],
                                  direction: 0, maximumY: 10, canVisit: { _ in true },
                                  material: { world[$0] ?? .empty }, moved: .empty, secondary: [],
                                  thermal: { $0 == self.origin ? .flame(fireElapsed: 0) : .zero })
        // Fire creates steam at water position (in writes), fire ages but does not extinguish
        // (thermal state in thermalWrites).
        XCTAssertEqual(action.writes.map(\.1), [Material.steam])
        XCTAssertEqual(action.moved, [water])
        let thermalWrites = action.thermalWrites.map(\.0)
        XCTAssertTrue(thermalWrites.contains(origin))
        XCTAssertTrue(thermalWrites.contains(water))
    }
}
