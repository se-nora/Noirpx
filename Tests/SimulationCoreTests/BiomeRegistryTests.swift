/// Tests for BiomeRegistry and ambient interpolation.
@testable import SimulationCore
import Testing
import WorldTestSupport
import simd
import Foundation

struct BiomeRegistryTests {

    // MARK: - Entry lookup

    @Test("Registry entry lookup by biome name")
    func testEntryLookupByName() {
        let registry = CaveBiomeRoster.registry

        let mossy = registry.entry(for: "Mossy Surface")
        #expect(mossy != nil)
        #expect(mossy?.displayName == "Mossy Surface")

        let collapsed = registry.entry(for: "Collapsed Mine")
        #expect(collapsed != nil)
        #expect(collapsed?.displayName == "Collapsed Mine")

        let unknown = registry.entry(for: "Unknown Biome")
        #expect(unknown == nil, "Unknown biome returns nil (fail-closed)")
    }

    @Test("Registry entry lookup by CaveBiomeBand")
    func testEntryLookupByBand() {
        let registry = CaveBiomeRoster.registry

        let band = CaveBiomeBand(name: "Test", rowRange: 0...10, biomeName: "Mossy Surface")
        let entry = registry.entry(for: band)
        #expect(entry != nil)
        #expect(entry?.displayName == "Mossy Surface")

        let unknownBand = CaveBiomeBand(name: "Test", rowRange: 0...10, biomeName: "Unknown")
        let nilEntry = registry.entry(for: unknownBand)
        #expect(nilEntry == nil, "Band with unknown biomeName returns nil (fail-closed)")
    }

    @Test("Registry allBiomeNames returns sorted keys")
    func testAllBiomeNames() {
        let registry = CaveBiomeRoster.registry
        let names = registry.allBiomeNames
        #expect(names.count == 8)
        #expect(names == names.sorted(), "Names must be sorted alphabetically")
        #expect(names == [
            "Coal Works",
            "Collapsed Mine",
            "Crystal Lab",
            "Ember Shafts",
            "Flooded Galleries",
            "Frozen Vault",
            "Fungal Hollow",
            "Mossy Surface"
        ])
    }

    // MARK: - Pinned ambient table

    @Test("Pinned ambient table: 8 biomes with exact ambientLight order and distinct colors")
    func testPinnedAmbientTable() {
        let registry = CaveBiomeRoster.registry

        let entries: [(String, SIMD3<Float>, Float)] = [
            ("Crystal Lab",      SIMD3<Float>(0.60, 0.50, 0.90), 0.80),
            ("Ember Shafts",     SIMD3<Float>(0.80, 0.40, 0.15), 0.70),
            ("Mossy Surface",    SIMD3<Float>(0.35, 0.45, 0.30), 0.65),
            ("Collapsed Mine",   SIMD3<Float>(0.55, 0.50, 0.40), 0.55),
            ("Flooded Galleries",SIMD3<Float>(0.25, 0.35, 0.55), 0.50),
            ("Fungal Hollow",    SIMD3<Float>(0.45, 0.30, 0.50), 0.50),
            ("Coal Works",       SIMD3<Float>(0.20, 0.20, 0.20), 0.45),
            ("Frozen Vault",     SIMD3<Float>(0.30, 0.50, 0.75), 0.35),
        ]

        for (name, expectedColor, expectedLight) in entries {
            let entry = registry.entry(for: name)
            #expect(entry != nil, "Missing entry for \(name)")
            #expect(entry?.ambientColor == expectedColor, "Color mismatch for \(name)")
            #expect(entry?.ambientLight == expectedLight, "Light mismatch for \(name)")
        }

        // Verify distinct colors
        let colors = entries.map { $0.1 }
        for i in 0..<colors.count {
            for j in (i+1)..<colors.count {
                #expect(colors[i] != colors[j], "Colors must be distinct: \(entries[i].0) vs \(entries[j].0)")
            }
        }
    }

    // MARK: - Fail-closed nil handling

    @Test("Fail-closed: unknown biome returns nil")
    func testUnknownBiomeReturnsNil() {
        let registry = CaveBiomeRoster.registry
        #expect(registry.entry(for: "NotABiome") == nil)
        #expect(registry.entry(for: "") == nil)
    }

    @Test("Fail-closed: Default biome name returns nil (synthetic bands use defaultEntry directly)")
    func testDefaultBiomeNameReturnsNil() {
        let registry = CaveBiomeRoster.registry
        #expect(registry.entry(for: "Default") == nil)
    }

    // MARK: - defaultEntry pinning

    @Test("defaultEntry has exact pinned values")
    func testDefaultEntryPinning() {
        let defaultEntry = BiomeRegistry.defaultEntry
        #expect(defaultEntry.displayName == "Default")
        #expect(defaultEntry.ambientColor == SIMD3<Float>(0.5, 0.5, 0.5))
        #expect(defaultEntry.ambientLight == 0.5)
        #expect(defaultEntry.hazards.isEmpty)
        #expect(defaultEntry.motifs.isEmpty)
        #expect(defaultEntry.palette == [.lava, .gold, .slime, .pitch, .ice])
    }

    // MARK: - Duplicate-key tests

    @Test("Duplicate displayName entries: last entry wins")
    func testDuplicateDisplayNameLastEntryWins() {
        let entry1 = BiomeRegistryEntry(
            displayName: "TestBiome",
            ambientColor: SIMD3<Float>(0.1, 0.1, 0.1),
            ambientLight: 0.1,
            ambientCelsius: 20,
            hazards: [],
            motifs: [],
            palette: []
        )
        let entry2 = BiomeRegistryEntry(
            displayName: "TestBiome",
            ambientColor: SIMD3<Float>(0.9, 0.9, 0.9),
            ambientLight: 0.9,
            ambientCelsius: 20,
            hazards: [.fallingIce],
            motifs: ["test"],
            palette: [.gold]
        )
        let registry = BiomeRegistry(entries: [entry1, entry2])
        let result = registry.entry(for: "TestBiome")
        #expect(result?.ambientLight == 0.9, "Last entry must win")
        #expect(result?.ambientColor == SIMD3<Float>(0.9, 0.9, 0.9))
        #expect(result?.hazards == [BiomeHazard.Kind.fallingIce])
        #expect(result?.motifs == ["test"])
        #expect(result?.palette == [.gold])
    }

    // MARK: - Dictionary initializer

    @Test("Dictionary-based BiomeRegistry construction")
    func testDictionaryInitializer() {
        let dict: [String: BiomeRegistryEntry] = [
            "TestBiome": BiomeRegistryEntry(
                displayName: "TestBiome",
                ambientColor: SIMD3<Float>(0.1, 0.2, 0.3),
                ambientLight: 0.4,
                ambientCelsius: 20,
                hazards: [.fallingIce],
                motifs: ["test"],
                palette: [.gold]
            )
        ]
        let registry = BiomeRegistry(entries: dict)
        let entry = registry.entry(for: "TestBiome")
        #expect(entry != nil)
        #expect(entry?.ambientColor == SIMD3<Float>(0.1, 0.2, 0.3))
        #expect(entry?.ambientLight == 0.4)
        #expect(entry?.hazards == [BiomeHazard.Kind.fallingIce])
        #expect(entry?.motifs == ["test"])
        #expect(entry?.palette == [.gold])
    }

    // MARK: - Deterministic construction

    @Test("Two BiomeRegistry constructions from same specs are equal")
    func testRegistryConstructionDeterministic() {
        let entries1 = CaveBiomeRoster.registry.allBiomeNames.map { name in
            let entry = CaveBiomeRoster.registry.entry(for: name)!
            return BiomeRegistryEntry(
                displayName: entry.displayName,
                ambientColor: entry.ambientColor,
                ambientLight: entry.ambientLight,
                ambientCelsius: entry.ambientCelsius,
                hazards: entry.hazards,
                motifs: entry.motifs,
                palette: entry.palette
            )
        }
        let entries2 = CaveBiomeRoster.registry.allBiomeNames.map { name in
            let entry = CaveBiomeRoster.registry.entry(for: name)!
            return BiomeRegistryEntry(
                displayName: entry.displayName,
                ambientColor: entry.ambientColor,
                ambientLight: entry.ambientLight,
                ambientCelsius: entry.ambientCelsius,
                hazards: entry.hazards,
                motifs: entry.motifs,
                palette: entry.palette
            )
        }
        let reg1 = BiomeRegistry(entries: entries1)
        let reg2 = BiomeRegistry(entries: entries2)
        #expect(reg1 == reg2, "Two registry constructions from same specs must be equal")
    }

    @Test("Two config(forLevel:height:) calls with same args are bit-identical")
    func testConfigDeterministic() {
        for level in 1...10 { // includes clamp to 8
            for height in [64, 128, 256, 512, 1024] {
                let config1 = CaveBiomeRoster.config(forLevel: level, height: height)
                let config2 = CaveBiomeRoster.config(forLevel: level, height: height)
                #expect(config1 == config2, "Config must be bit-identical for level \(level) height \(height)")
            }
        }
    }

    @Test("collapsedMine configs are bit-identical across calls")
    func testCollapsedMineDeterministic() {
        for height in [64, 128, 256, 512, 1024] {
            let config1 = CaveBiomeConfig.collapsedMine(height: height)
            let config2 = CaveBiomeConfig.collapsedMine(height: height)
            #expect(config1 == config2, "collapsedMine must be bit-identical for height \(height)")
        }
    }

    @Test("defaultForHeight configs are bit-identical across calls")
    func testDefaultForHeightDeterministic() {
        for height in [64, 128, 256, 512, 1024] {
            let config1 = CaveBiomeConfig.defaultForHeight(height)
            let config2 = CaveBiomeConfig.defaultForHeight(height)
            #expect(config1 == config2, "defaultForHeight must be bit-identical for height \(height)")
        }
    }

    @Test("All level×height combos including collapsedMine/defaultForHeight are deterministic")
    func testAllConfigCombosDeterministic() {
        for level in 1...8 {
            for height in [64, 128, 256] {
                let c1 = CaveBiomeRoster.config(forLevel: level, height: height)
                let c2 = CaveBiomeRoster.config(forLevel: level, height: height)
                #expect(c1 == c2)
            }
        }
        for height in [64, 128, 256] {
            let c1 = CaveBiomeConfig.collapsedMine(height: height)
            let c2 = CaveBiomeConfig.collapsedMine(height: height)
            #expect(c1 == c2)

            let d1 = CaveBiomeConfig.defaultForHeight(height)
            let d2 = CaveBiomeConfig.defaultForHeight(height)
            #expect(d1 == d2)
        }
    }

    // MARK: - Precondition crash coverage (run in isolated child processes)

    @Test("Entry init traps on ambientLight < 0")
    func testEntryPreconditionLowLight() {
        let code = """
        _ = BiomeRegistryEntry(
            displayName: "Test",
            ambientColor: SIMD3<Float>(0.5, 0.5, 0.5),
            ambientLight: -0.1,
            ambientCelsius: 20,
            hazards: [],
            motifs: [],
            palette: []
        )
        """
        let result = runPreconditionTest(code)
        // Precondition failure traps with SIGTRAP (signal 5 on arm64) or SIGILL (signal 4 on x86_64); terminationStatus returns raw signal
        let isTrapSignal = result.exitCode == 5 || result.exitCode == 4
        #expect(isTrapSignal, "Expected trap signal (SIGTRAP=5 or SIGILL=4) on ambientLight < 0, got \(result.exitCode): \(result.output)")
    }

    @Test("Entry init traps on ambientLight > 1")
    func testEntryPreconditionHighLight() {
        let code = """
        _ = BiomeRegistryEntry(
            displayName: "Test",
            ambientColor: SIMD3<Float>(0.5, 0.5, 0.5),
            ambientLight: 1.1,
            ambientCelsius: 20,
            hazards: [],
            motifs: [],
            palette: []
        )
        """
        let result = runPreconditionTest(code)
        // Precondition failure traps with SIGTRAP (signal 5 on arm64) or SIGILL (signal 4 on x86_64); terminationStatus returns raw signal
        let isTrapSignal = result.exitCode == 5 || result.exitCode == 4
        #expect(isTrapSignal, "Expected trap signal (SIGTRAP=5 or SIGILL=4) on ambientLight > 1, got \(result.exitCode): \(result.output)")
    }

    // MARK: - Digest stability

    @Test("digestVersion is 24")
    func testDigestVersion() {
        #expect(SimulationSnapshot.digestVersion == 24)
    }

    @Test("Digest stability: same seed+size+config produces identical session digest")
    func testConfigDigestStability() throws {
        let seed: UInt64 = DailyWorld.seed
        let size = (width: 128, height: 64)
        let config = CaveBiomeRoster.config(forLevel: 3, height: size.height)

        // Create two runs with identical inputs and compare their digests
        var run1 = try CaveRun(seed: seed, width: size.width, height: size.height, biomeConfig: config)
        var run2 = try CaveRun(seed: seed, width: size.width, height: size.height, biomeConfig: config)

        // Advance both runs by the same number of ticks
        for _ in 0..<10 {
            try run1.advance(horizontal: 0, jump: false)
            try run2.advance(horizontal: 0, jump: false)
        }

        let digest1 = run1.simulation.snapshot.digest
        let digest2 = run2.simulation.snapshot.digest

        #expect(digest1 == digest2, "Snapshot digests must be identical for same seed, size, and config")
    }

    @Test("Digest stability: collapsedMine produces identical digests across runs")
    func testCollapsedMineDigestStability() throws {
        let seed: UInt64 = DailyWorld.seed
        let height = 128
        let config = CaveBiomeConfig.collapsedMine(height: height)

        var run1 = try CaveRun(seed: seed, width: 128, height: height, biomeConfig: config)
        var run2 = try CaveRun(seed: seed, width: 128, height: height, biomeConfig: config)

        for _ in 0..<10 {
            try run1.advance(horizontal: 0, jump: false)
            try run2.advance(horizontal: 0, jump: false)
        }

        let digest1 = run1.simulation.snapshot.digest
        let digest2 = run2.simulation.snapshot.digest

        #expect(digest1 == digest2, "collapsedMine digests must be identical for same seed, size, and config")
    }

    @Test("Digest stability: defaultForHeight produces identical digests across runs")
    func testDefaultForHeightDigestStability() throws {
        let seed: UInt64 = DailyWorld.seed
        let height = 128
        let config = CaveBiomeConfig.defaultForHeight(height)

        var run1 = try CaveRun(seed: seed, width: 128, height: height, biomeConfig: config)
        var run2 = try CaveRun(seed: seed, width: 128, height: height, biomeConfig: config)

        for _ in 0..<10 {
            try run1.advance(horizontal: 0, jump: false)
            try run2.advance(horizontal: 0, jump: false)
        }

        let digest1 = run1.simulation.snapshot.digest
        let digest2 = run2.simulation.snapshot.digest

        #expect(digest1 == digest2, "defaultForHeight digests must be identical for same seed, size, and config")
    }

    // MARK: - Digest baseline stability

    @Test("Digest baseline stability: same seed+size+config reproduces pre-change digest")
    func testDigestBaselineStability() throws {
        // Pre-change baseline for seed 0xDEADBEEF, width 128, height 64, level 3, 10 ticks
        // This digest was recorded before the BiomeRegistry changes.
        // If the BiomeRegistry changes semantics, this test will fail and the baseline must be updated intentionally.
        // Re-pinned for digest version 21, which appends the liquid flow field,
        // for rulesVersion 31, where the phased schedule became the only material pass,
        // for digest version 22, which adds biome structure rooms to roster worlds,
        // and for digest version 23 (saved debris), which moves only the version word.
        // Re-pinned for the wider biome creature rosters (no version change): the run
        // is level 1, whose creatures changed (was 3_478_975_482_513_364_251).
        // Re-pinned for rulesVersion 38, whose caves have room for the planned body
        // (was 18_295_344_010_634_402_497).
        // Re-pinned for digest version 24, which replaces the cell heat with the
        // thermal fields and turn counters (was 10_872_131_349_994_802_657).
        let expectedDigest: UInt64 = 12_296_085_638_836_406_595

        let seed: UInt64 = 0xDEADBEEF
        let size = (width: 128, height: 64)
        let config = CaveBiomeRoster.config(forLevel: 3, height: size.height)

        var run = try CaveRun(seed: seed, width: size.width, height: size.height, biomeConfig: config)
        for _ in 0..<10 {
            try run.advance(horizontal: 0, jump: false)
        }

        let digest = run.simulation.snapshot.digest
        #expect(digest == expectedDigest, "Digest must match pre-change baseline")
    }

    // MARK: - ambientAt interpolation

    @Test("ambientAt: single-band config returns that band's ambient for all rows")
    func testAmbientAtSingleBand() {
        let band = CaveBiomeBand(
            name: "single",
            rowRange: 0...9,
            biomeName: "Test",
            ambientColor: SIMD3<Float>(0.1, 0.2, 0.3),
            ambientLight: 0.4
        )
        let config = CaveBiomeConfig(bands: [band], transitionRows: 1)

        for row in 0...9 {
            let (color, light) = config.ambientAt(row: row)
            #expect(color == SIMD3<Float>(0.1, 0.2, 0.3), "Row \(row) color mismatch")
            #expect(light == 0.4, "Row \(row) light mismatch")
        }
    }

    @Test("ambientAt: out-of-range rows clamp to nearest band")
    func testAmbientAtOutOfRangeClamp() {
        let deep = CaveBiomeBand(name: "deep", rowRange: 5...9, biomeName: "Test", ambientColor: SIMD3<Float>(0.5, 0.5, 0.5), ambientLight: 0.5)
        let surface = CaveBiomeBand(name: "surface", rowRange: 0...4, biomeName: "Test", ambientColor: SIMD3<Float>(0.1, 0.2, 0.3), ambientLight: 0.4)
        let config = CaveBiomeConfig(bands: [deep, surface], transitionRows: 1)

        // row < 0 -> surface (top)
        let (c1, l1) = config.ambientAt(row: -5)
        #expect(c1 == SIMD3<Float>(0.1, 0.2, 0.3))
        #expect(l1 == 0.4)

        // row >= height -> deep (bottom)
        let (c2, l2) = config.ambientAt(row: 20)
        #expect(c2 == SIMD3<Float>(0.5, 0.5, 0.5))
        #expect(l2 == 0.5)
    }

    @Test("ambientAt: transitionRows=1 boundary row returns shallower band ambient")
    func testAmbientAtTransitionRows1Boundary() {
        let surfaceColor = SIMD3<Float>(0.1, 0.2, 0.3)
        let surfaceLight: Float = 0.4
        let deepColor = SIMD3<Float>(0.5, 0.6, 0.7)
        let deepLight: Float = 0.8

        let deep = CaveBiomeBand(name: "deep", rowRange: 5...9, biomeName: "Test", ambientColor: deepColor, ambientLight: deepLight)
        let surface = CaveBiomeBand(name: "surface", rowRange: 0...4, biomeName: "Test", ambientColor: surfaceColor, ambientLight: surfaceLight)
        let config = CaveBiomeConfig(bands: [deep, surface], transitionRows: 1)

        // Boundary is surface.rowRange.upperBound = 4
        // transitionRows=1: zone = [4, 4], returns shallower (surface) ambient
        let (color, light) = config.ambientAt(row: 4)
        #expect(color == surfaceColor)
        #expect(light == surfaceLight)
    }

    @Test("ambientAt: transitionRows=2 three-row blend (t=0, 0.5, 1)")
    func testAmbientAtTransitionRows2Blend() {
        let surfaceColor = SIMD3<Float>(0.0, 0.0, 0.0)
        let surfaceLight: Float = 0.0
        let deepColor = SIMD3<Float>(1.0, 1.0, 1.0)
        let deepLight: Float = 1.0

        let deep = CaveBiomeBand(name: "deep", rowRange: 5...9, biomeName: "Test", ambientColor: deepColor, ambientLight: deepLight)
        let surface = CaveBiomeBand(name: "surface", rowRange: 0...4, biomeName: "Test", ambientColor: surfaceColor, ambientLight: surfaceLight)
        let config = CaveBiomeConfig(bands: [deep, surface], transitionRows: 2)

        // Boundary = 4, zone = [3, 4, 5]
        // row 3 (shallower side) -> t=0 -> surface
        let (c3, l3) = config.ambientAt(row: 3)
        #expect(c3 == surfaceColor)
        #expect(l3 == surfaceLight)

        // row 4 (boundary) -> t=0.5 -> 50/50
        let (c4, l4) = config.ambientAt(row: 4)
        #expect(c4 == SIMD3<Float>(0.5, 0.5, 0.5))
        #expect(l4 == 0.5)

        // row 5 (deeper side) -> t=1 -> deep
        let (c5, l5) = config.ambientAt(row: 5)
        #expect(c5 == deepColor)
        #expect(l5 == deepLight)
    }

    @Test("ambientAt: three-band config with distinct ambients covers pure bands and both boundaries")
    func testAmbientAtThreeBandDistinct() {
        // surface: row 0-2, ambient (0.0, 0.0, 0.0), light 0.0
        // middle:  row 3-5, ambient (0.5, 0.5, 0.5), light 0.5
        // deep:    row 6-8, ambient (1.0, 1.0, 1.0), light 1.0
        // transitionRows = 2: zones = [2,3,4] (surface/middle) and [5,6,7] (middle/deep)

        let surface = CaveBiomeBand(name: "surface", rowRange: 0...2, biomeName: "Test", ambientColor: SIMD3<Float>(0.0, 0.0, 0.0), ambientLight: 0.0)
        let middle = CaveBiomeBand(name: "middle", rowRange: 3...5, biomeName: "Test", ambientColor: SIMD3<Float>(0.5, 0.5, 0.5), ambientLight: 0.5)
        let deep = CaveBiomeBand(name: "deep", rowRange: 6...8, biomeName: "Test", ambientColor: SIMD3<Float>(1.0, 1.0, 1.0), ambientLight: 1.0)
        let config = CaveBiomeConfig(bands: [deep, middle, surface], transitionRows: 2)

        // Pure surface (row 0, 1)
        let (c0, l0) = config.ambientAt(row: 0)
        #expect(c0 == SIMD3<Float>(0.0, 0.0, 0.0))
        #expect(l0 == 0.0)

        // Surface/middle boundary at row 2 (shallower=surface.rowRange.upperBound=2)
        // transitionRows=2: zone = [1, 2, 3]
        // row 1: t=0 -> surface
        let (c1, l1) = config.ambientAt(row: 1)
        #expect(c1 == SIMD3<Float>(0.0, 0.0, 0.0))
        #expect(l1 == 0.0)

        // row 2: t=0.5 -> 50/50 surface/middle
        let (c2, l2) = config.ambientAt(row: 2)
        #expect(c2 == SIMD3<Float>(0.25, 0.25, 0.25))
        #expect(l2 == 0.25)

        // row 3: t=1 -> middle
        let (c3, l3) = config.ambientAt(row: 3)
        #expect(c3 == SIMD3<Float>(0.5, 0.5, 0.5))
        #expect(l3 == 0.5)

        // Pure middle (row 4)
        let (c4, l4) = config.ambientAt(row: 4)
        #expect(c4 == SIMD3<Float>(0.5, 0.5, 0.5))
        #expect(l4 == 0.5)

        // Middle/deep boundary at row 5 (shallower=middle.rowRange.upperBound=5)
        // zone = [4, 5, 6]
        // row 4 already tested as middle pure
        // row 5: t=0.5 -> 50/50 middle/deep
        let (c5, l5) = config.ambientAt(row: 5)
        #expect(c5 == SIMD3<Float>(0.75, 0.75, 0.75))
        #expect(l5 == 0.75)

        // row 6: t=1 -> deep
        let (c6, l6) = config.ambientAt(row: 6)
        #expect(c6 == SIMD3<Float>(1.0, 1.0, 1.0))
        #expect(l6 == 1.0)

        // Pure deep (row 7, 8)
        let (c7, l7) = config.ambientAt(row: 7)
        #expect(c7 == SIMD3<Float>(1.0, 1.0, 1.0))
        #expect(l7 == 1.0)
    }

    // MARK: - ambientAt edge cases near row 0

    @Test("ambientAt: row -1 and -2 near row-0 transition return surface band")
    func testAmbientAtNegativeRowsNearSurfaceTransition() {
        // surface band: rows 0-4, deep band: rows 5-9
        // transitionRows = 2: surface/middle boundary at row 4, zone = [3, 4, 5]
        // row -1, -2 should clamp to surface band (topmost)
        let deep = CaveBiomeBand(name: "deep", rowRange: 5...9, biomeName: "Test", ambientColor: SIMD3<Float>(1.0, 1.0, 1.0), ambientLight: 1.0)
        let surface = CaveBiomeBand(name: "surface", rowRange: 0...4, biomeName: "Test", ambientColor: SIMD3<Float>(0.0, 0.0, 0.0), ambientLight: 0.0)
        let config = CaveBiomeConfig(bands: [deep, surface], transitionRows: 2)

        // row -2, -1 -> surface (clamped)
        let (cNeg2, lNeg2) = config.ambientAt(row: -2)
        #expect(cNeg2 == SIMD3<Float>(0.0, 0.0, 0.0))
        #expect(lNeg2 == 0.0)

        let (cNeg1, lNeg1) = config.ambientAt(row: -1)
        #expect(cNeg1 == SIMD3<Float>(0.0, 0.0, 0.0))
        #expect(lNeg1 == 0.0)
    }

    // MARK: - All-biome wiring

    @Test("All eight biomes: every band for levels 1–8 matches registry entry")
    func testAllBiomesWiring() {
        let registry = CaveBiomeRoster.registry
        for level in 1...8 {
            for height in [64, 128, 256] {
                let config = CaveBiomeRoster.config(forLevel: level, height: height)
                let biomeName = CaveBiomeRoster.biomeName(forLevel: level)
                let expectedEntry = registry.entry(for: biomeName)
                #expect(expectedEntry != nil, "Missing registry entry for \(biomeName) at level \(level)")

                for band in config.bands {
                    #expect(band.biomeName == biomeName, "Level \(level) height \(height) band \(band.name): biomeName mismatch")
                    #expect(band.ambientColor == expectedEntry!.ambientColor, "Level \(level) height \(height) band \(band.name): ambientColor mismatch")
                    #expect(band.ambientLight == expectedEntry!.ambientLight, "Level \(level) height \(height) band \(band.name): ambientLight mismatch")
                }
            }
        }
    }

    // MARK: - BiomeSpec fields validation

    @Test("All 8 registry entries have required ambient/hazard/motif/palette fields")
    func testAllRegistryEntriesHaveRequiredFields() {
        let registry = CaveBiomeRoster.registry
        for name in registry.allBiomeNames {
            let entry = registry.entry(for: name)!
            // ambientLight in range
            #expect(entry.ambientLight >= 0.0 && entry.ambientLight <= 1.0, "\(name): ambientLight out of range")
            // ambientColor non-zero (not a strict requirement but sanity check)
            #expect(entry.ambientColor != SIMD3<Float>(0,0,0), "\(name): ambientColor is zero")
            // hazards array accessible (may be empty)
            _ = entry.hazards
            // motifs array accessible
            _ = entry.motifs
            // palette array accessible
            _ = entry.palette
        }
    }

    @Test("Frozen Vault has fallingIce hazard; others have empty hazards")
    func testHazards() {
        let registry = CaveBiomeRoster.registry
        for name in registry.allBiomeNames {
            let entry = registry.entry(for: name)!
            if name == "Frozen Vault" {
                #expect(entry.hazards == [BiomeHazard.Kind.fallingIce], "Frozen Vault must have fallingIce hazard")
            } else {
                #expect(entry.hazards.isEmpty, "\(name) must have empty hazards")
            }
        }
    }

    @Test("Exact hazards, motifs, and palettes for all eight registry entries")
    func testExactHazardsMotifsPalettes() {
        let registry = CaveBiomeRoster.registry

        let expected: [String: ([BiomeHazard.Kind], [String], [Material])] = [
            "Mossy Surface": ([], ["mossColumn", "rootCanopy", "glowingPool"], [.slime, .gold, .pitch, .ice, .water]),
            "Collapsed Mine": ([], ["timberSupport", "minecartTrack", "oreVein"], [.pitch, .gold, .lava, .slime, .acid]),
            "Coal Works": ([], ["coalSeam", "shaftElevator", "sootVent"], [.pitch, .gold, .lava, .slime, .ash]),
            "Flooded Galleries": ([], ["stalactiteForest", "crystalPool", "submergedRuins"], [.water, .ice, .pitch, .slime, .gold]),
            "Frozen Vault": ([.fallingIce], ["iceSpear", "frostCrystal", "glacialCrevasse"], [.ice, .pitch, .gold, .slime, .crystal]),
            "Fungal Hollow": ([], ["mushroomCap", "myceliumWeb", "sporeVent"], [.slime, .pitch, .gold, .lava, .blood]),
            "Ember Shafts": ([], ["basaltColumn", "magmaVein", "ashDune"], [.lava, .pitch, .gold, .slime, .acid]),
            "Crystal Lab": ([], ["crystalCluster", "resonantChamber", "prismWall"], [.gold, .ice, .lava, .pitch, .slime]),
        ]

        for (name, (expectedHazards, expectedMotifs, expectedPalette)) in expected {
            let entry = registry.entry(for: name)
            #expect(entry != nil, "Missing entry for \(name)")
            #expect(entry?.hazards == expectedHazards, "\(name): hazards mismatch")
            #expect(entry?.motifs == expectedMotifs, "\(name): motifs mismatch")
            #expect(entry?.palette == expectedPalette, "\(name): palette mismatch")
        }
    }

    @Test("Collapsed Mine bands use Collapsed Mine registry entry ambient (0.55 light)")
    func testCollapsedMineBandsUseRegistryAmbient() {
        let config = CaveBiomeConfig.collapsedMine(height: 128)
        for band in config.bands {
            #expect(band.biomeName == "Collapsed Mine")
            #expect(band.ambientLight == 0.55, "Collapsed Mine band ambientLight must be 0.55")
            #expect(band.ambientColor == SIMD3<Float>(0.55, 0.50, 0.40), "Collapsed Mine band ambientColor mismatch")
        }
    }

    @Test("defaultForHeight bands use Default biomeName and defaultEntry ambient")
    func testDefaultForHeightBandsUseDefaultEntry() {
        let config = CaveBiomeConfig.defaultForHeight(128)
        let defaultEntry = BiomeRegistry.defaultEntry
        for band in config.bands {
            #expect(band.biomeName == "Default")
            #expect(band.ambientColor == defaultEntry.ambientColor)
            #expect(band.ambientLight == defaultEntry.ambientLight)
        }
    }
}

// MARK: - Helper for precondition tests

private func runPreconditionTest(_ code: String) -> (exitCode: Int32, output: String) {
    // Derive the package root from this test file's location, then the release build artifact dir
    let thisFile = URL(fileURLWithPath: #filePath)
    let packageRoot = thisFile.deletingLastPathComponent()  // Tests/SimulationCoreTests
        .deletingLastPathComponent()  // Tests
        .deletingLastPathComponent()  // package root
    
    let binPath = packageRoot.appendingPathComponent(".build/release").path
    let modulePath = binPath  // .swiftmodule is alongside binaries in release
    
    let fm = FileManager.default
    guard fm.fileExists(atPath: binPath) else {
        return (-1, "Release build not found at \(binPath); run `swift build -c release` first")
    }
    guard fm.fileExists(atPath: modulePath + "/SimulationCore.swiftmodule/arm64-apple-macos.swiftmodule") ||
          fm.fileExists(atPath: modulePath + "/SimulationCore.swiftmodule/x86_64-apple-macos.swiftmodule") else {
        return (-1, "SimulationCore module not found in \(modulePath)")
    }

    // Compile a test binary linked against the built SimulationCore module
    let tempDir = fm.temporaryDirectory
    let testName = "PreconditionTest_\(UUID().uuidString)"
    let sourceURL = tempDir.appendingPathComponent("\(testName).swift")
    let binaryURL = tempDir.appendingPathComponent(testName)
    
    let fullCode = """
    import Foundation
    import simd
    import SimulationCore
    \(code)
    """
    try! fullCode.write(to: sourceURL, atomically: true, encoding: .utf8)

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/swiftc")
    process.arguments = [
        "-I", modulePath,
        "-L", binPath,
        "-lSimulationCore",
        "-o", binaryURL.path,
        sourceURL.path
    ]

    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe

    do {
        try process.run()
        process.waitUntilExit()
        let compileOutput = pipe.fileHandleForReading.readDataToEndOfFile()
        let compileOutputStr = String(data: compileOutput, encoding: .utf8) ?? ""
        
        if process.terminationStatus != 0 {
            try? fm.removeItem(at: sourceURL)
            return (process.terminationStatus, "Compilation failed: \(compileOutputStr)")
        }

        // Run the compiled binary
        let runProcess = Process()
        runProcess.executableURL = binaryURL
        runProcess.arguments = []
        runProcess.environment = ["DYLD_LIBRARY_PATH": binPath]

        let runPipe = Pipe()
        runProcess.standardOutput = runPipe
        runProcess.standardError = runPipe

        try runProcess.run()
        runProcess.waitUntilExit()
        let runOutput = runPipe.fileHandleForReading.readDataToEndOfFile()
        let runOutputStr = String(data: runOutput, encoding: .utf8) ?? ""
        
        let status = runProcess.terminationStatus
        let output = "exit=\(status) output=\(runOutputStr)"

        try? fm.removeItem(at: sourceURL)
        try? fm.removeItem(at: binaryURL)
        return (status, output)
    } catch {
        try? fm.removeItem(at: sourceURL)
        try? fm.removeItem(at: binaryURL)
        return (-1, "Failed to run process: \(error)")
    }
}
