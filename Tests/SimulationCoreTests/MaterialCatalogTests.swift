import XCTest
@testable import SimBenchmark
@testable import SimulationCore

/// Pins every catalog row to literal values taken from the per-material
/// overrides and switches the catalog replaces. The literals are never read
/// back from the catalog.
final class MaterialCatalogTests: XCTestCase {
    private struct Row {
        let material: Material
        let rawValue: UInt8
        let stepper: MaterialStepper
        let phase: MaterialPhase
        let hardness: Int
        let combustion: (ignition: UInt16, burnout: UInt16)?
        let corrodibility: UInt8
        let blastFire: UInt8
        let blastSteam: UInt8
        let meltPoint: UInt16?
        let condensationPoint: UInt16?
        /// B blocksCharacter, P passThrough, I indestructible, A contactActor, C canBurn.
        let tags: String
        let assetName: String
        let acts: Bool
        let usesDirection: Bool
    }

    private static let rows: [Row] = [
        Row(material: .empty, rawValue: 0, stepper: .empty, phase: .empty, hardness: 0, combustion: nil,
            corrodibility: 0, blastFire: 0, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
            tags: "", assetName: "empty", acts: false, usesDirection: false),
        Row(material: .solid, rawValue: 1, stepper: .solid, phase: .static, hardness: 90, combustion: nil,
            corrodibility: 1, blastFire: 10, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
            tags: "B", assetName: "rock", acts: false, usesDirection: false),
        Row(material: .sand, rawValue: 2, stepper: .sand, phase: .powder, hardness: 30, combustion: nil,
            corrodibility: 1, blastFire: 30, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
            tags: "B", assetName: "sand", acts: true, usesDirection: true),
        Row(material: .water, rawValue: 3, stepper: .water, phase: .liquid, hardness: 5, combustion: nil,
            corrodibility: 0, blastFire: 0, blastSteam: 40, meltPoint: nil, condensationPoint: nil,
            tags: "", assetName: "water", acts: true, usesDirection: true),
        Row(material: .fire, rawValue: 4, stepper: .fire, phase: .energy, hardness: 0, combustion: nil,
            corrodibility: 0, blastFire: 0, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
            tags: "PA", assetName: "fire", acts: true, usesDirection: false),
        Row(material: .pitch, rawValue: 5, stepper: .pitch, phase: .static, hardness: 10,
            combustion: (ignition: 100, burnout: 64),
            corrodibility: 0, blastFire: 30, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
            tags: "BAC", assetName: "pitch", acts: true, usesDirection: false),
        Row(material: .oil, rawValue: 6, stepper: .oil, phase: .liquid, hardness: 5,
            combustion: (ignition: 80, burnout: 48),
            corrodibility: 0, blastFire: 30, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
            tags: "AC", assetName: "oil", acts: true, usesDirection: true),
        Row(material: .steam, rawValue: 7, stepper: .steam, phase: .gas, hardness: 0, combustion: nil,
            corrodibility: 0, blastFire: 0, blastSteam: 0, meltPoint: nil, condensationPoint: 50,
            tags: "P", assetName: "steam", acts: true, usesDirection: true),
        Row(material: .lava, rawValue: 8, stepper: .lava, phase: .liquid, hardness: 20, combustion: nil,
            corrodibility: 0, blastFire: 20, blastSteam: 40, meltPoint: nil, condensationPoint: nil,
            tags: "A", assetName: "lava", acts: true, usesDirection: true),
        Row(material: .acid, rawValue: 9, stepper: .acid, phase: .liquid, hardness: 15, combustion: nil,
            corrodibility: 0, blastFire: 0, blastSteam: 40, meltPoint: nil, condensationPoint: nil,
            tags: "A", assetName: "acid", acts: true, usesDirection: true),
        Row(material: .blood, rawValue: 10, stepper: .blood, phase: .liquid, hardness: 5,
            combustion: (ignition: 60, burnout: 24),
            corrodibility: 0, blastFire: 30, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
            tags: "AC", assetName: "blood", acts: true, usesDirection: true),
        Row(material: .slime, rawValue: 11, stepper: .slime, phase: .liquid, hardness: 15, combustion: nil,
            corrodibility: 0, blastFire: 30, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
            tags: "", assetName: "slime", acts: true, usesDirection: true),
        Row(material: .ice, rawValue: 12, stepper: .ice, phase: .static, hardness: 40, combustion: nil,
            corrodibility: 0, blastFire: 0, blastSteam: 40, meltPoint: 50, condensationPoint: nil,
            tags: "B", assetName: "ice", acts: true, usesDirection: true),
        Row(material: .gunpowder, rawValue: 13, stepper: .gunpowder, phase: .powder, hardness: 5, combustion: nil,
            corrodibility: 0, blastFire: 30, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
            tags: "B", assetName: "gunpowder", acts: true, usesDirection: true),
        Row(material: .gold, rawValue: 14, stepper: .gold, phase: .powder, hardness: 60, combustion: nil,
            corrodibility: 0, blastFire: 10, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
            tags: "B", assetName: "gold", acts: true, usesDirection: true),
        Row(material: .magicLiquid, rawValue: 15, stepper: .magicLiquid, phase: .liquid, hardness: 10,
            combustion: nil,
            corrodibility: 0, blastFire: 30, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
            tags: "A", assetName: "magicLiquid", acts: true, usesDirection: true),
        Row(material: .sanctuaryWall, rawValue: 16, stepper: .sanctuaryWall, phase: .static, hardness: 255,
            combustion: nil,
            corrodibility: 0, blastFire: 0, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
            tags: "BI", assetName: "sanctuaryWall", acts: false, usesDirection: false),
        Row(material: .crystal, rawValue: 17, stepper: .sanctuaryWall, phase: .static, hardness: 255,
            combustion: nil,
            corrodibility: 0, blastFire: 0, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
            tags: "B", assetName: "crystal", acts: false, usesDirection: false),
        Row(material: .corpse, rawValue: 18, stepper: .corpse, phase: .powder, hardness: 20,
            combustion: (ignition: 60, burnout: 40),
            corrodibility: 1, blastFire: 30, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
            tags: "BAC", assetName: "corpse", acts: true, usesDirection: true),
        Row(material: .bone, rawValue: 19, stepper: .bone, phase: .powder, hardness: 50, combustion: nil,
            corrodibility: 0, blastFire: 0, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
            tags: "B", assetName: "bone", acts: true, usesDirection: true),
        Row(material: .ash, rawValue: 20, stepper: .ash, phase: .powder, hardness: 5, combustion: nil,
            corrodibility: 0, blastFire: 0, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
            tags: "B", assetName: "ash", acts: true, usesDirection: true),
        Row(material: .topsoil, rawValue: 21, stepper: .topsoil, phase: .powder, hardness: 15, combustion: nil,
            corrodibility: 2, blastFire: 20, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
            tags: "B", assetName: "topsoil", acts: true, usesDirection: true),
        Row(material: .sandstone, rawValue: 22, stepper: .sandstone, phase: .static, hardness: 70, combustion: nil,
            corrodibility: 2, blastFire: 10, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
            tags: "B", assetName: "sandstone", acts: false, usesDirection: false),
        Row(material: .denseRock, rawValue: 23, stepper: .denseRock, phase: .static, hardness: 95, combustion: nil,
            corrodibility: 2, blastFire: 5, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
            tags: "B", assetName: "denseRock", acts: false, usesDirection: false),
        Row(material: .volcanicRock, rawValue: 24, stepper: .volcanicRock, phase: .static, hardness: 85, combustion: nil,
            corrodibility: 2, blastFire: 10, blastSteam: 20, meltPoint: nil, condensationPoint: nil,
            tags: "B", assetName: "volcanicRock", acts: false, usesDirection: false),
        Row(material: .permafrost, rawValue: 25, stepper: .permafrost, phase: .static, hardness: 30, combustion: nil,
            corrodibility: 2, blastFire: 10, blastSteam: 40, meltPoint: 30, condensationPoint: nil,
            tags: "B", assetName: "permafrost", acts: true, usesDirection: true),
        Row(material: .coal, rawValue: 26, stepper: .coal, phase: .powder, hardness: 20, combustion: (80, 80),
            corrodibility: 2, blastFire: 20, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
            tags: "BAC", assetName: "coal", acts: true, usesDirection: true),
        Row(material: .wood, rawValue: 27, stepper: .wood, phase: .static, hardness: 35, combustion: (120, 100),
            corrodibility: 2, blastFire: 30, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
            tags: "BAC", assetName: "wood", acts: true, usesDirection: false),
        Row(material: .metal, rawValue: 28, stepper: .metal, phase: .static, hardness: 255, combustion: nil,
            corrodibility: 0, blastFire: 0, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
            tags: "B", assetName: "metal", acts: false, usesDirection: false),
        Row(material: .glass, rawValue: 29, stepper: .glass, phase: .static, hardness: 200, combustion: nil,
            corrodibility: 0, blastFire: 0, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
            tags: "B", assetName: "glass", acts: false, usesDirection: false),
    ]

    private static let rawValueNames: [UInt8: String] = [
        0: "empty", 1: "solid", 2: "sand", 3: "water", 4: "fire", 5: "pitch", 6: "oil", 7: "steam",
        8: "lava", 9: "acid", 10: "blood", 11: "slime", 12: "ice", 13: "gunpowder", 14: "gold",
        15: "magicLiquid", 16: "sanctuaryWall", 17: "crystal", 18: "corpse", 19: "bone", 20: "ash",
        21: "topsoil", 22: "sandstone", 23: "denseRock", 24: "volcanicRock", 25: "permafrost",
        26: "coal", 27: "wood", 28: "metal", 29: "glass",
    ]

    func testEveryMaterialHasOneRowWithBoundedValues() {
        XCTAssertEqual(Material.allCases.count, 30)
        XCTAssertEqual(Self.rows.count, 30)
        XCTAssertEqual(Self.rows.map(\.material), Material.allCases)
        for material in Material.allCases {
            XCTAssertEqual(Self.rawValueNames[material.rawValue], "\(material)")
            let row = material.properties
            XCTAssertLessThanOrEqual(Int(row.hardness), 255, "\(material)")
            XCTAssertLessThanOrEqual(row.blastFireChance, 100, "\(material)")
            XCTAssertLessThanOrEqual(row.blastSteamChance, 100, "\(material)")
            XCTAssertGreaterThanOrEqual(row.viscosity, 1, "\(material)")
            if let combustion = row.combustion {
                XCTAssertGreaterThan(combustion.burnoutAge, 0, "\(material)")
            }
            for point in [row.meltPoint, row.freezePoint, row.boilPoint, row.condensationPoint] {
                if let point {
                    XCTAssertGreaterThan(point, 0, "\(material)")
                }
            }
        }
        let flammable = Material.allCases.filter { $0.properties.combustion != nil }
        XCTAssertEqual(flammable, [.pitch, .oil, .blood, .corpse, .coal, .wood])
    }

    func testRowsMatchTheLiteralTable() {
        let tagLetters: [(Character, MaterialProperties.Tags)] = [
            ("B", .blocksCharacter), ("P", .passThrough), ("I", .indestructible),
            ("A", .contactActor), ("C", .canBurn),
        ]
        for expected in Self.rows {
            let material = expected.material
            let row = material.properties
            let name = "\(material)"
            XCTAssertEqual(material.rawValue, expected.rawValue, name)
            XCTAssertEqual(row.stepper, expected.stepper, name)
            XCTAssertEqual(row.phase, expected.phase, name)
            XCTAssertEqual(Int(row.hardness), expected.hardness, name)
            XCTAssertEqual(material.hardness, expected.hardness, name)
            XCTAssertEqual(row.combustion?.ignitionThreshold, expected.combustion?.ignition, name)
            XCTAssertEqual(row.combustion?.burnoutAge, expected.combustion?.burnout, name)
            XCTAssertEqual(MaterialBehavior.forMaterial(material).ignitionThreshold,
                           expected.combustion?.ignition, name)
            XCTAssertEqual(row.corrodibility, expected.corrodibility, name)
            XCTAssertEqual(row.blastFireChance, expected.blastFire, name)
            XCTAssertEqual(row.blastSteamChance, expected.blastSteam, name)
            XCTAssertEqual(row.meltPoint, expected.meltPoint, name)
            XCTAssertEqual(row.condensationPoint, expected.condensationPoint, name)
            XCTAssertNil(row.freezePoint, name)
            XCTAssertNil(row.boilPoint, name)
            XCTAssertEqual(row.viscosity, material == .slime ? 3 : 1, name)
            XCTAssertEqual(row.solubility, 0, name)
            XCTAssertEqual(row.conductivity, 0, name)
            XCTAssertEqual(row.stainEffect, 0, name)

            for (letter, tag) in tagLetters {
                XCTAssertEqual(row.tags.contains(tag), expected.tags.contains(letter), "\(name) \(letter)")
            }
            XCTAssertEqual(material.blocksCharacter, expected.tags.contains("B"), name)
            XCTAssertEqual(Material.isPassThrough(material), expected.tags.contains("P"), name)
            XCTAssertEqual(material.isIndestructible, expected.tags.contains("I"), name)
            XCTAssertEqual(MaterialContact.isActor(material), expected.tags.contains("A"), name)
            XCTAssertEqual(MaterialContact.canBurn(material), expected.tags.contains("C"), name)
            XCTAssertEqual(MaterialContact.canBurn(material), row.isFlammable, name)

            XCTAssertEqual(material.isPowder, expected.phase == .powder, name)
            XCTAssertEqual(MaterialBehavior.forMaterial(material).isPowder, expected.phase == .powder, name)
            XCTAssertEqual(material.assetName, expected.assetName, name)

            XCTAssertEqual(MaterialBehavior.acts(for: material), expected.acts, name)
            XCTAssertEqual(MaterialBehavior.usesDirection(for: material), expected.usesDirection, name)
            XCTAssertEqual(MaterialBehavior.forMaterial(material).acts, expected.acts, name)
            XCTAssertEqual(MaterialBehavior.forMaterial(material).usesDirection, expected.usesDirection, name)
        }
    }

    /// Collision asks for a row at every cell it looks at, so reading one must not
    /// allocate, in Debug either.
    func testReadingARowAllocatesNothing() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        for expected in Self.rows {
            let material = expected.material
            var blocks = material.blocksCharacter
            let count = try meter.count { blocks = material.blocksCharacter }
            XCTAssertEqual(count.callingThread, 0, "\(material)")
            XCTAssertEqual(blocks, expected.tags.contains("B"), "\(material)")
        }
    }

    func testFlammableBehaviorsBurnOutAtTheirRowAge() {
        XCTAssertEqual(MaterialBehavior.pitch.burnoutAge, 64)
        XCTAssertEqual(MaterialBehavior.oil.burnoutAge, 48)
        XCTAssertEqual(MaterialBehavior.blood.burnoutAge, 24)
        XCTAssertEqual(MaterialBehavior.corpse.burnoutAge, 40)
        XCTAssertEqual(MaterialBehavior.coal.burnoutAge, 80)
        XCTAssertEqual(MaterialBehavior.wood.burnoutAge, 100)
    }

    func testCorrodibleSetAndHeatThresholds() {
        let columnGated = Material.allCases.filter {
            $0.properties.corrodibility == MaterialProperties.Corrodibility.columnGated
        }
        XCTAssertEqual(columnGated, [.solid, .sand, .corpse])
        let hardnessScaled = Material.allCases.filter {
            $0.properties.corrodibility == MaterialProperties.Corrodibility.hardnessScaled
        }
        XCTAssertEqual(hardnessScaled, [.topsoil, .sandstone, .denseRock, .volcanicRock, .permafrost, .coal, .wood])
        XCTAssertEqual(IceBehavior.meltThreshold, 50)
        XCTAssertEqual(SteamBehavior.condensationThreshold, 50)
        XCTAssertEqual(Material.slime.properties.viscosity, 3)
        XCTAssertEqual(PermafrostBehavior.meltThreshold, 30)
    }

    func testDiggabilityMatchesTheOriginalGuardChain() {
        for expected in Self.rows {
            for digPower in 0...255 {
                let original: Bool
                if expected.material == .empty || expected.tags.contains("P") || !expected.tags.contains("B")
                    || expected.tags.contains("I") {
                    original = false
                } else {
                    original = expected.hardness > 0 && expected.hardness <= digPower
                }
                XCTAssertEqual(Material.isDiggable(expected.material, digPower: digPower), original,
                               "\(expected.material) at digPower \(digPower)")
            }
        }
        XCTAssertEqual(Material.crystal.hardness, 255)
        XCTAssertFalse(Material.crystal.isIndestructible)
        XCTAssertTrue(Material.isDiggable(.crystal, digPower: 255))
        XCTAssertFalse(Material.isDiggable(.crystal, digPower: 254))
    }

    func testDensityOrdersSinkingPairs() {
        func density(_ material: Material) -> UInt8 { material.properties.density }
        for mover in [Material.sand, .bone, .gold, .gunpowder, .ice, .corpse, .topsoil, .permafrost, .coal] {
            XCTAssertGreaterThan(density(mover), density(.water), "\(mover) over water")
            XCTAssertGreaterThan(density(mover), density(.oil), "\(mover) over oil")
        }
        XCTAssertGreaterThan(density(.water), density(.oil))
        XCTAssertGreaterThan(density(.acid), density(.oil))
        XCTAssertGreaterThan(density(.water), density(.steam))
        XCTAssertGreaterThan(density(.oil), density(.steam))
        XCTAssertLessThanOrEqual(density(.blood), density(.oil))
        XCTAssertLessThanOrEqual(density(.ash), density(.oil))
        XCTAssertLessThanOrEqual(density(.ash), density(.water))
    }

    func testSharedSteppersMatchTheirHomeRow() {
        for material in Material.allCases {
            let behavior = MaterialBehavior.forMaterial(material)
            let home = behavior.material.properties
            let row = material.properties
            let name = "\(material)"
            XCTAssertEqual(home.stepper, row.stepper, name)
            XCTAssertEqual(home.phase, row.phase, name)
            XCTAssertEqual(Int(home.hardness), Int(row.hardness), name)
            XCTAssertEqual(home.combustion, row.combustion, name)
            XCTAssertEqual(home.viscosity, row.viscosity, name)
            XCTAssertEqual(home.meltPoint, row.meltPoint, name)
            XCTAssertEqual(home.condensationPoint, row.condensationPoint, name)
            XCTAssertEqual(behavior.hardness, material.hardness, name)
        }
        for stepper in MaterialStepper.allCases {
            XCTAssertEqual(MaterialCatalog.withBehavior(stepper: stepper) { $0.material.properties.stepper }, stepper)
        }
        XCTAssertTrue(MaterialBehavior.forMaterial(.crystal) === MaterialBehavior.sanctuaryWall)
    }
}
