import XCTest
@testable import SimulationCore

final class CaveBiomeRosterTests: XCTestCase {

    // MARK: - Roster structure

    func testRosterHasEightBiomes() {
        XCTAssertEqual(CaveBiomeRoster.biomes.count, 8, "Expected 8 biomes in roster")
        XCTAssertEqual(CaveBiomeRoster.allSpecsCount, 8)
    }

    func testBiomeNamesDistinct() {
        let names = CaveBiomeRoster.biomes.map { $0.bands.first?.name ?? "" }
        XCTAssertEqual(Set(names).count, names.count, "Biome names must be distinct")
    }

    // MARK: - Config construction validity

    func testConfigConstructsValidBandsAtStandardHeights() {
        for height in [128, 64, 32] {
            for level in 1...8 {
                let config = CaveBiomeRoster.config(forLevel: level, height: height)
                // Bands must cover [0, height-1]
                XCTAssertEqual(config.bands.first?.rowRange.upperBound, height - 1,
                               "Level \(level) height \(height): top band doesn't cover h-1")
                XCTAssertEqual(config.bands.last?.rowRange.lowerBound, 0,
                               "Level \(level) height \(height): bottom band doesn't cover 0")
                // Bands must be contiguous
                if config.bands.count >= 2 {
                    for i in 0..<(config.bands.count - 1) {
                        XCTAssertEqual(config.bands[i].rowRange.lowerBound,
                                       config.bands[i + 1].rowRange.upperBound + 1,
                                       "Level \(level) height \(height): bands not contiguous at index \(i)")
                    }
                }
                // All density multipliers must be > 0
                for band in config.bands {
                    for (_, density) in band.densities {
                        XCTAssertGreaterThan(density.multiplier, 0,
                                             "Level \(level) height \(height): density multiplier must be > 0")
                    }
                }
            }
        }
    }

    // MARK: - Material mix differs per biome

    func testMaterialMixDiffersPerBiome() {
        let heights: [Int] = [128]
        var materialProfiles: [String: [Material: Int]] = [:]
        for level in 1...8 {
            let config = CaveBiomeRoster.config(forLevel: level, height: heights[0])
            // Sum density multipliers per material across bands (signature)
            var profile: [Material: Double] = [:]
            for band in config.bands {
                for (material, density) in band.densities {
                    profile[material, default: 0] += density.multiplier
                }
            }
            materialProfiles[config.bands.first?.name ?? "unknown"] = profile.mapValues { Int($0) }
        }

        let biomeNames = Array(materialProfiles.keys)
        for i in 0..<biomeNames.count {
            for j in (i + 1)..<biomeNames.count {
                let profileI = materialProfiles[biomeNames[i]]!
                let profileJ = materialProfiles[biomeNames[j]]!
                let allMaterials = Set(profileI.keys).union(profileJ.keys)
                var differs = false
                for material in allMaterials {
                    if profileI[material, default: 0] != profileJ[material, default: 0] {
                        differs = true
                        break
                    }
                }
                XCTAssertTrue(differs, "\(biomeNames[i]) and \(biomeNames[j]) have identical material mix")
            }
        }
    }

    // MARK: - Carve params differ per biome

    func testCarveParamsDifferPerBiome() {
        let configs = (1...8).map { level in CaveBiomeRoster.config(forLevel: level, height: 128) }
        for i in 0..<configs.count {
            for j in (i + 1)..<configs.count {
                let configI = configs[i]
                let configJ = configs[j]
                var differs = false
                for (bandI, bandJ) in zip(configI.bands, configJ.bands) {
                    if bandI.carveThreshold != bandJ.carveThreshold ||
                       bandI.carveFrequency != bandJ.carveFrequency {
                        differs = true
                        break
                    }
                }
                XCTAssertTrue(differs, "\(configI.bands.first?.name ?? "") and \(configJ.bands.first?.name ?? "") have identical carve params")
            }
        }
    }

    // MARK: - Selection clamping

    func testSelectionClamps() {
        XCTAssertEqual(CaveBiomeRoster.config(forLevel: 0, height: 128),
                       CaveBiomeRoster.config(forLevel: 1, height: 128))
        XCTAssertEqual(CaveBiomeRoster.config(forLevel: 100, height: 128),
                       CaveBiomeRoster.config(forLevel: 8, height: 128))
    }

    func testBiomeNameClamps() {
        XCTAssertEqual(CaveBiomeRoster.biomeName(forLevel: 0), "Mossy Surface")
        XCTAssertEqual(CaveBiomeRoster.biomeName(forLevel: 100), "Crystal Lab")
    }

    // MARK: - Deterministic construction

    func testDeterministicConstruction() {
        for level in 1...8 {
            let c1 = CaveBiomeRoster.config(forLevel: level, height: 128)
            let c2 = CaveBiomeRoster.config(forLevel: level, height: 128)
            XCTAssertEqual(c1, c2, "Level \(level): config not deterministic")
        }
    }

    // MARK: - Ranged kinds

    /// Spitling joins the roster at level 3, burstback at 4, turretmoth at 5, and
    /// every level after holds all three; levels 1-2 are pinned line by line.
    func testRangedKindsFirstAppearAtLevelsThreeFourFive() {
        let ranged: [Creature.Kind] = [.spitling, .burstback, .turretmoth]
        let expected: [[Creature.Kind]] = [
            [], [],
            [.spitling],
            [.spitling, .burstback],
            [.spitling, .burstback, .turretmoth],
            [.spitling, .burstback, .turretmoth],
            [.spitling, .burstback, .turretmoth],
            [.spitling, .burstback, .turretmoth],
        ]
        let spatialRules: Set<String> = ["validFloor", "air"]
        for level in 1...8 {
            let roster = CaveBiomeRoster.config(forLevel: level, height: 128).creatureRoster
            let entries = roster.filter { ranged.contains($0.kind) }
            XCTAssertEqual(entries.map(\.kind), expected[level - 1], "Level \(level): ranged kinds")
            for entry in entries {
                XCTAssertGreaterThan(entry.countBudget, 0, "Level \(level) \(entry.kind): countBudget")
                XCTAssertTrue(Set(entry.spawnRules).isSubset(of: spatialRules),
                              "Level \(level) \(entry.kind): spawnRules \(entry.spawnRules) are not spatial-only")
            }
        }

        let levelOne = [
            CreatureRosterEntry(kind: .crawler, countBudget: 3, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .scuttler, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .bounder, countBudget: 1, depthScaling: 0.8, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .slimeskimmer, countBudget: 1, depthScaling: 1.0, spawnRules: ["validFloor", "inSlime"]),
            CreatureRosterEntry(kind: .cowardmite, countBudget: 1, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .healmender, countBudget: 1, depthScaling: 1.0, spawnRules: ["validFloor", "air"]),
        ]
        let levelTwo = [
            CreatureRosterEntry(kind: .basher, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .crawler, countBudget: 2, depthScaling: 1.2, spawnRules: ["validFloor", "nearLava"]),
            CreatureRosterEntry(kind: .skitter, countBudget: 1, depthScaling: 0.5, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .emberwing, countBudget: 1, depthScaling: 0.8, spawnRules: ["validFloor", "nearLava", "air"]),
            CreatureRosterEntry(kind: .suicidegrub, countBudget: 1, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .healmender, countBudget: 1, depthScaling: 1.0, spawnRules: ["validFloor", "air"]),
            CreatureRosterEntry(kind: .cowardmite, countBudget: 1, depthScaling: 1.0, spawnRules: ["validFloor"]),
        ]
        XCTAssertEqual(CaveBiomeRoster.config(forLevel: 1, height: 128).creatureRoster, levelOne)
        XCTAssertEqual(CaveBiomeRoster.config(forLevel: 2, height: 128).creatureRoster, levelTwo)
    }

    // MARK: - Roster accessibility

    func testRosterAccessibility() {
        // Verify all 8 expected names are present
        let names = (1...8).map { CaveBiomeRoster.biomeName(forLevel: $0) }
        XCTAssertEqual(names[0], "Mossy Surface")
        XCTAssertEqual(names[1], "Collapsed Mine")
        XCTAssertEqual(names[2], "Coal Works")
        XCTAssertEqual(names[3], "Flooded Galleries")
        XCTAssertEqual(names[4], "Frozen Vault")
        XCTAssertEqual(names[5], "Fungal Hollow")
        XCTAssertEqual(names[6], "Ember Shafts")
        XCTAssertEqual(names[7], "Crystal Lab")
    }
}
