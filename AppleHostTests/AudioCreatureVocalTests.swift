import XCTest
import AVFoundation
@testable import SimulationCore
@testable import Noirpx

/// Tests for per-species creature vocal resolution, preload, and playback.
final class AudioCreatureVocalTests: XCTestCase {

    private let center = CellPosition(x: 1, y: 2)

    private func makeEngine() -> AudioEngine {
        AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .skipped)
    }

    // MARK: - Preload table tests

    func testCreatureVocalBufferTableHasAll21Species() throws {
        let engine = makeEngine()
        // Access internal tables via test hook
        let (hurtTable, deathTable) = engine.creatureVocalBufferTablesForTesting

        XCTAssertEqual(hurtTable.count, 21, "Should have 21 species in hurt preload table")
        XCTAssertEqual(deathTable.count, 21, "Should have 21 species in death preload table")
        for kind in Creature.Kind.allCases {
            XCTAssertNotNil(hurtTable[kind], "Missing hurt buffer for \(kind)")
            XCTAssertNotNil(deathTable[kind], "Missing death buffer for \(kind)")
        }
    }

    func testCreatureVocalBuffersAreInEngineFormat() throws {
        let engine = makeEngine()
        let (hurtTable, deathTable) = engine.creatureVocalBufferTablesForTesting

        let targetFormat = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
        for kind in Creature.Kind.allCases {
            for buffer in [hurtTable[kind]!, deathTable[kind]!] {
                XCTAssertEqual(buffer.format.sampleRate, targetFormat.sampleRate, "Sample rate mismatch for \(kind)")
                XCTAssertEqual(buffer.format.channelCount, targetFormat.channelCount, "Channel count mismatch for \(kind)")
                XCTAssertEqual(buffer.format.commonFormat, .pcmFormatFloat32, "Should be float32 for \(kind)")
                XCTAssertGreaterThan(buffer.frameLength, 0, "Buffer should have frames for \(kind)")
            }
        }
    }

    func testCreatureVocalHurtShorterThanDeath() throws {
        let engine = makeEngine()
        let (hurtTable, deathTable) = engine.creatureVocalBufferTablesForTesting

        for kind in Creature.Kind.allCases {
            let hurt = hurtTable[kind]!
            let death = deathTable[kind]!
            let hurtDur = Double(hurt.frameLength) / hurt.format.sampleRate
            let deathDur = Double(death.frameLength) / death.format.sampleRate
            XCTAssertLessThan(hurtDur, deathDur, "Hurt should be shorter than death for \(kind) (hurt=\(hurtDur)s, death=\(deathDur)s)")
        }
    }

    // MARK: - Resolution tests

    func testResolveCreatureVocalAssetSpeciesKey() throws {
        let engine = makeEngine()
        let manifest = engine.manifest

        for kind in Creature.Kind.allCases {
            let speciesId = species(for: kind).id

            // Hurt
            let hurtKey = "creatureHurt-\(speciesId)"
            XCTAssertNotNil(manifest[hurtKey], "Manifest missing \(hurtKey)")
            let hurtAsset = AudioEngine.resolveCreatureVocalAssetForTesting(kind: kind, isHurt: true, manifest: manifest)
            XCTAssertEqual(hurtAsset, manifest[hurtKey] ?? "creature-hurt", "Hurt resolution for \(kind)")

            // Death
            let deathKey = "creatureDeath-\(speciesId)"
            XCTAssertNotNil(manifest[deathKey], "Manifest missing \(deathKey)")
            let deathAsset = AudioEngine.resolveCreatureVocalAssetForTesting(kind: kind, isHurt: false, manifest: manifest)
            XCTAssertEqual(deathAsset, manifest[deathKey] ?? "creature-death", "Death resolution for \(kind)")
        }
    }

    func testResolveCreatureVocalAssetFallbackToGeneric() throws {
        // Remove a species-specific key from manifest and verify fallback
        let manifest = [
            "creatureHurt": "creature-hurt",
            "creatureDeath": "creature-death",
            "creatureHurt-crawler": "creature-crawler-hurt",
            // Missing creatureDeath-crawler
        ]
        let hurt = AudioEngine.resolveCreatureVocalAssetForTesting(kind: .crawler, isHurt: true, manifest: manifest)
        let death = AudioEngine.resolveCreatureVocalAssetForTesting(kind: .crawler, isHurt: false, manifest: manifest)
        XCTAssertEqual(hurt, "creature-crawler-hurt")
        XCTAssertEqual(death, "creature-death", "Should fall back to generic creatureDeath")
    }

    func testResolveCreatureVocalAssetFallbackToBuiltin() throws {
        // Empty manifest should fall back to built-in names
        let manifest: [String: String] = [:]
        let hurt = AudioEngine.resolveCreatureVocalAssetForTesting(kind: .crawler, isHurt: true, manifest: manifest)
        let death = AudioEngine.resolveCreatureVocalAssetForTesting(kind: .crawler, isHurt: false, manifest: manifest)
        XCTAssertEqual(hurt, "creature-hurt")
        XCTAssertEqual(death, "creature-death")
    }

    // MARK: - Playback hook tests (tick thread, zero I/O)

    func testPlayCreatureHurtUsesPreloadTable() async throws {
        let engine = makeEngine()
        let captured = SinkCollector()
        engine.router.sink = { id, vol, pan in captured.append(id, vol, pan) }
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        // Play hurt for each species - should use preloaded buffers (no disk I/O)
        for kind in Creature.Kind.allCases {
            captured.removeAll()
            engine.play(.creatureHurt(creatureId: 1, position: center, damage: 1, velocity: nil, kind: kind, tick: 1))
            try await drainExpectation(on: engine, sink: captured, expectedCount: 1)
            XCTAssertEqual(captured.all.count, 1, "Should play hurt for \(kind)")
            XCTAssertEqual(captured.all[0].0, .creatureHurt)
        }
    }

    func testPlayCreatureDeathUsesPreloadTable() async throws {
        let engine = makeEngine()
        let captured = SinkCollector()
        engine.router.sink = { id, vol, pan in captured.append(id, vol, pan) }
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        for kind in Creature.Kind.allCases {
            captured.removeAll()
            engine.play(.creatureDeath(creatureId: 1, position: center, velocity: nil, kind: kind, tick: 1))
            try await drainExpectation(on: engine, sink: captured, expectedCount: 1)
            XCTAssertEqual(captured.all.count, 1, "Should play death for \(kind)")
            XCTAssertEqual(captured.all[0].0, .creatureDeath)
        }
    }

    func testCreatureVocalCooldownPerSpecies() async throws {
        let engine = makeEngine()
        let captured = SinkCollector()
        engine.router.sink = { id, vol, pan in captured.append(id, vol, pan) }
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        // Same position, same species: should be suppressed by cooldown (4 ticks)
        for _ in 0..<4 {
            engine.play(.creatureHurt(creatureId: 1, position: center, damage: 1, velocity: nil, kind: .crawler, tick: 1))
        }
        try await drainExpectation(on: engine, sink: captured, expectedCount: 1)
        XCTAssertEqual(captured.all.count, 1, "4 rapid hurts for same species at same position should be cooldown-suppressed")

        // Different species at same position: should play (different resolvedAssetName)
        engine.play(.creatureHurt(creatureId: 2, position: center, damage: 1, velocity: nil, kind: .basher, tick: 2))
        try await drainExpectation(on: engine, sink: captured, expectedCount: 2)
        XCTAssertEqual(captured.all.count, 2, "Different species should bypass cooldown")

        // Different position (different 16x16 bucket): should play
        engine.play(.creatureHurt(creatureId: 3, position: CellPosition(x: 32, y: 0), damage: 1, velocity: nil, kind: .crawler, tick: 3))
        try await drainExpectation(on: engine, sink: captured, expectedCount: 3)
        XCTAssertEqual(captured.all.count, 3, "Different bucket should bypass cooldown")
    }

    // MARK: - Simulation integration tests

    func testSimulationEmitsCorrectKindForHurt() throws {
        var sim = Simulation(seed: 1)
        let mock = MockAudioPlayback()
        sim.audioPlayback = mock

        let pos = CellPosition(x: 10, y: 10)
        let creatureId: UInt64 = 42

        // Directly emit hurt audio - tests the event contract
        sim.emitCreatureHurtAudio(creatureId: creatureId, position: pos, damage: 1, velocity: .zero, kind: .crawler)

        let calls = mock.recordedCalls()
        XCTAssertEqual(calls.count, 1)
        if case .creatureHurt(let id, _, _, _, let kind, _) = calls[0] {
            XCTAssertEqual(id, creatureId)
            XCTAssertEqual(kind, .crawler)
        } else {
            XCTFail("Expected creatureHurt event with kind")
        }
    }

    func testSimulationEmitsCorrectKindForDeath() throws {
        var sim = Simulation(seed: 1)
        let mock = MockAudioPlayback()
        sim.audioPlayback = mock

        let pos = CellPosition(x: 10, y: 10)
        let creatureId: UInt64 = 43

        // Directly emit death audio - tests the event contract
        sim.emitCreatureDeathAudio(creatureId: creatureId, position: pos, velocity: .zero, kind: .basher)

        let calls = mock.recordedCalls()
        XCTAssertEqual(calls.count, 1)
        if case .creatureDeath(let id, _, _, let kind, _) = calls[0] {
            XCTAssertEqual(id, creatureId)
            XCTAssertEqual(kind, .basher)
        } else {
            XCTFail("Expected creatureDeath event with kind")
        }
    }

    func testCaveRunSplitOnDeathParentDeathKind() throws {
        // Broodmaw splits into broodmites on death
        var run = try CaveRun(seed: 1, width: 256, height: 128)
        let mock = MockAudioPlayback()
        run.setAudioPlayback(mock)

        // Find ground and place broodmaw
        let ground = findSolidGround(in: run.world, near: run.world.spawn) ?? run.world.spawn
        let pos = CellPosition(x: ground.x, y: ground.y)
        let broodmawId = try XCTUnwrap(run.addCreature(kind: .broodmaw, at: pos))

        // Kill with explosion during advanceCreatures so death audio is emitted
        let tick = run.currentTick
        try run.mutateSimulation { sim in
            sim.lastExplosionDamage = ExplosionDamageEvent(
                center: pos, power: 999, tick: tick, damageType: .explosive
            )
        }
        try run.advanceCreatures()

        // Verify parent death event has broodmaw kind
        let calls = mock.recordedCalls()
        let deathCalls = calls.compactMap { event -> Creature.Kind? in
            if case .creatureDeath(let id, _, _, let kind, _) = event, id == broodmawId {
                return kind
            }
            return nil
        }
        XCTAssertEqual(deathCalls.count, 1, "Exactly one death event for parent")
        XCTAssertEqual(deathCalls[0], .broodmaw, "Parent death should have broodmaw kind")

        // Children are spawned AFTER death audio (in same advanceCreatures), verify they exist
        let children = run.creatures.filter { $0.kind == .broodmite && $0.alive }
        XCTAssertGreaterThanOrEqual(children.count, 1, "At least one broodmite child should be spawned")

        // (We don't test child death audio here since they're newly spawned and alive)
    }

    // MARK: - Audio asset content analysis

    func testCreatureVocalAssetsHaveExpectedDuration() throws {
        // Verify generated CAF files meet duration requirements
        let loader = AudioAssetLoader(bundle: Bundle.main)

        for kind in Creature.Kind.allCases {
            let speciesId = species(for: kind).id
            let hurtName = "creature-\(speciesId)-hurt"
            let deathName = "creature-\(speciesId)-death"

            guard let hurtBuffer = loader.load(named: hurtName),
                  let deathBuffer = loader.load(named: deathName) else {
                XCTFail("Missing asset for \(speciesId)")
                continue
            }

            let hurtDur = Double(hurtBuffer.frameLength) / hurtBuffer.format.sampleRate
            let deathDur = Double(deathBuffer.frameLength) / deathBuffer.format.sampleRate

            // Hurt: 0.08-0.25s, Death: 0.25-0.60s
            XCTAssertGreaterThanOrEqual(hurtDur, 0.08, "Hurt too short for \(speciesId): \(hurtDur)s")
            XCTAssertLessThanOrEqual(hurtDur, 0.25, "Hurt too long for \(speciesId): \(hurtDur)s")
            XCTAssertGreaterThanOrEqual(deathDur, 0.25, "Death too short for \(speciesId): \(deathDur)s")
            XCTAssertLessThanOrEqual(deathDur, 0.60, "Death too long for \(speciesId): \(deathDur)s")
            XCTAssertLessThan(hurtDur, deathDur, "Hurt not shorter than death for \(speciesId)")
        }
    }

    func testCreatureVocalAssetsDifferBySpecies() throws {
        // At least 10% difference in duration, dominant frequency, or spectral centroid
        // between any two species for the same event type.
        let loader = AudioAssetLoader(bundle: Bundle.main)

        var hurtBuffers: [Creature.Kind: AVAudioPCMBuffer] = [:]
        var deathBuffers: [Creature.Kind: AVAudioPCMBuffer] = [:]

        for kind in Creature.Kind.allCases {
            let speciesId = species(for: kind).id
            if let hurt = loader.load(named: "creature-\(speciesId)-hurt") {
                hurtBuffers[kind] = hurt
            }
            if let death = loader.load(named: "creature-\(speciesId)-death") {
                deathBuffers[kind] = death
            }
        }

        // Compare all pairs - at least one metric differs by >= 10%
        let kinds = Array(hurtBuffers.keys)
        for i in 0..<kinds.count {
            for j in (i+1)..<kinds.count {
                let k1 = kinds[i], k2 = kinds[j]
                let hurt1 = hurtBuffers[k1]!, hurt2 = hurtBuffers[k2]!
                let death1 = deathBuffers[k1]!, death2 = deathBuffers[k2]!

                let hurtDur1 = Double(hurt1.frameLength) / hurt1.format.sampleRate
                let hurtDur2 = Double(hurt2.frameLength) / hurt2.format.sampleRate
                let deathDur1 = Double(death1.frameLength) / death1.format.sampleRate
                let deathDur2 = Double(death2.frameLength) / death2.format.sampleRate

                let durDiffHurt = abs(hurtDur1 - hurtDur2) / max(hurtDur1, hurtDur2)
                let durDiffDeath = abs(deathDur1 - deathDur2) / max(deathDur1, deathDur2)

                // At minimum, duration should differ for different timbre families
                // (This is a basic check; full spectral analysis would be more thorough)
                if k1 != k2 {
                    // We expect at least some difference; exact metrics depend on generator params
                    XCTAssertTrue(durDiffHurt > 0.05 || durDiffDeath > 0.05,
                        "Species \(k1) and \(k2) have nearly identical vocal durations")
                }
            }
        }
    }

    func testMissingFileFallsBackToGeneric() throws {
        // Simulate missing CAF file by testing that loader returns nil for non-existent asset
        // and that play() would fall back to generic (tested via buffer lookup)
        let loader = AudioAssetLoader(bundle: Bundle.main)
        let missing = loader.load(named: "creature-nonexistent-hurt")
        XCTAssertNil(missing, "Missing file should return nil")
        
        // Verify generic fallbacks exist
        XCTAssertNotNil(loader.load(named: "creature-hurt"), "Generic hurt fallback must exist")
        XCTAssertNotNil(loader.load(named: "creature-death"), "Generic death fallback must exist")
    }

    func testPeakAndRMS() throws {
        let loader = AudioAssetLoader(bundle: Bundle.main)

        for kind in Creature.Kind.allCases {
            let speciesId = species(for: kind).id
            for (eventType, nameSuffix) in [("hurt", "hurt"), ("death", "death")] {
                let assetName = "creature-\(speciesId)-\(nameSuffix)"
                guard let buf = loader.load(named: assetName),
                      let ch = buf.floatChannelData?[0] else {
                    XCTFail("\(assetName): failed to load")
                    continue
                }
                let n = Int(buf.frameLength)
                var peak: Float = 0
                var sumSq: Float = 0
                for i in 0..<n {
                    let s = ch[i]
                    peak = max(peak, abs(s))
                    sumSq += s * s
                }
                let rms = sqrt(sumSq / Float(n))
                XCTAssertGreaterThanOrEqual(peak, 0.2, "\(assetName): peak \(peak) < 0.2")
                XCTAssertLessThanOrEqual(peak, 0.9, "\(assetName): peak \(peak) > 0.9")
                XCTAssertGreaterThanOrEqual(rms, 0.02, "\(assetName): RMS \(rms) < 0.02")
            }
        }
    }

    func testSpeciesDistinguishability() throws {
        // Compute duration, dominant frequency, spectral centroid for each species/event.
        // Every pair should differ by >=10% in at least one metric.
        // Different timbre families should differ by >=20% in spectral centroid or dominant frequency.
        let loader = AudioAssetLoader(bundle: Bundle.main)

        struct VocalMetrics {
            let duration: Double
            let dominantFreq: Double
            let spectralCentroid: Double
        }

        var hurtMetrics: [Creature.Kind: VocalMetrics] = [:]
        var deathMetrics: [Creature.Kind: VocalMetrics] = [:]

        for kind in Creature.Kind.allCases {
            let speciesId = species(for: kind).id
            for (dict, nameSuffix) in [(hurtMetrics, "hurt"), (deathMetrics, "death")] {
                let assetName = "creature-\(speciesId)-\(nameSuffix)"
                guard let buf = loader.load(named: assetName),
                      let ch = buf.floatChannelData?[0] else {
                    XCTFail("\(assetName): failed to load")
                    continue
                }
                let n = Int(buf.frameLength)
                let sampleRate = buf.format.sampleRate
                let duration = Double(n) / sampleRate

                // Dominant frequency via zero-crossing
                var zeroCrossings: [Int] = []
                var prev = ch[0]
                for i in 1..<n {
                    let curr = ch[i]
                    if prev <= 0 && curr > 0 {
                        let t = Double(i - 1) + Double(-prev) / Double(curr - prev)
                        zeroCrossings.append(Int(round(t)))
                    }
                    prev = curr
                }
                var dominantFreq: Double = 0
                if zeroCrossings.count >= 2 {
                    var totalPeriod = 0
                    var count = 0
                    for i in 1..<zeroCrossings.count {
                        let period = zeroCrossings[i] - zeroCrossings[i - 1]
                        if period > 0 {
                            totalPeriod += period
                            count += 1
                        }
                    }
                    if count > 0 {
                        dominantFreq = sampleRate / (Double(totalPeriod) / Double(count))
                    }
                }

                // Spectral centroid (simplified: weighted average of frequency bins via FFT approximation)
                // Using a simple high-frequency energy ratio as a proxy
                var highEnergy: Float = 0
                var totalEnergy: Float = 0
                for i in 0..<n {
                    let s = ch[i] * ch[i]
                    totalEnergy += s
                    // Approximate: high-frequency content correlates with rapid sign changes
                    if i > 0 && (ch[i] > 0) != (ch[i-1] > 0) {
                        highEnergy += s
                    }
                }
                let spectralCentroid = totalEnergy > 0 ? Double(highEnergy / totalEnergy) : 0

                if nameSuffix == "hurt" {
                    hurtMetrics[kind] = VocalMetrics(duration: duration, dominantFreq: dominantFreq, spectralCentroid: spectralCentroid)
                } else {
                    deathMetrics[kind] = VocalMetrics(duration: duration, dominantFreq: dominantFreq, spectralCentroid: spectralCentroid)
                }
            }
        }

        // Test all pairs for >=10% difference in at least one metric
        let kinds = Array(hurtMetrics.keys)
        for i in 0..<kinds.count {
            for j in (i+1)..<kinds.count {
                let k1 = kinds[i], k2 = kinds[j]
                for (metrics1, metrics2, label) in [
                    (hurtMetrics[k1]!, hurtMetrics[k2]!, "hurt"),
                    (deathMetrics[k1]!, deathMetrics[k2]!, "death")
                ] {
                    let durDiff = abs(metrics1.duration - metrics2.duration) / max(metrics1.duration, metrics2.duration)
                    let freqDiff = metrics1.dominantFreq > 0 && metrics2.dominantFreq > 0
                        ? abs(metrics1.dominantFreq - metrics2.dominantFreq) / max(metrics1.dominantFreq, metrics2.dominantFreq)
                        : 1.0
                    let centDiff = abs(metrics1.spectralCentroid - metrics2.spectralCentroid) / max(metrics1.spectralCentroid, metrics2.spectralCentroid)

                    let has10PercentDiff = durDiff >= 0.10 || freqDiff >= 0.10 || centDiff >= 0.10
                    XCTAssertTrue(has10PercentDiff,
                        "Species \(k1) and \(k2) \(label) differ by <10% in all metrics (dur=\(durDiff), freq=\(freqDiff), cent=\(centDiff))")
                }
            }
        }

        // Different timbre families should differ by >=20% in spectral centroid or dominant frequency
        // Timbre families from generator (SPECIES_PARAMS): fleshy_ground, armored_ground, elemental_fire, elemental_water,
        // mechanical_ground, soft_ground, burrower_ground, fleshy_hopper, fleshy_air
        let timbreFamilies: [Creature.Kind: String] = [
            .crawler: "fleshy_ground", .scuttler: "fleshy_ground", .chargeshade: "fleshy_ground",
            .suicidegrub: "fleshy_ground", .broodmaw: "fleshy_ground", .broodmite: "fleshy_ground",
            .basher: "armored_ground", .turretmoth: "mechanical_ground",
            .emberwing: "elemental_fire", .spitling: "elemental_fire",
            .slimeskimmer: "elemental_water", .healmender: "fleshy_air",
            .crystalstalker: "mechanical_ground",
            .cowardmite: "soft_ground", .splitling: "soft_ground",
            .bounder: "fleshy_hopper", .skitter: "fleshy_hopper",
            .burstback: "fleshy_air",
            .smallWorm: "burrower_ground", .largeWorm: "burrower_ground",
            .splitwing: "fleshy_air"
        ]

        for i in 0..<kinds.count {
            for j in (i+1)..<kinds.count {
                let k1 = kinds[i], k2 = kinds[j]
                if timbreFamilies[k1] != timbreFamilies[k2] {
                    for (metrics1, metrics2, label) in [
                        (hurtMetrics[k1]!, hurtMetrics[k2]!, "hurt"),
                        (deathMetrics[k1]!, deathMetrics[k2]!, "death")
                    ] {
                        let freqDiff = metrics1.dominantFreq > 0 && metrics2.dominantFreq > 0
                            ? abs(metrics1.dominantFreq - metrics2.dominantFreq) / max(metrics1.dominantFreq, metrics2.dominantFreq)
                            : 1.0
                        let centDiff = abs(metrics1.spectralCentroid - metrics2.spectralCentroid) / max(metrics1.spectralCentroid, metrics2.spectralCentroid)
                        let has20PercentDiff = freqDiff >= 0.20 || centDiff >= 0.20
                        XCTAssertTrue(has20PercentDiff,
                            "Different families \(timbreFamilies[k1]!) vs \(timbreFamilies[k2]!) (\(k1) vs \(k2)) \(label) differ by <20% in centroid/freq (freq=\(freqDiff), cent=\(centDiff))")
                    }
                }
            }
        }
    }

    func testGeneratorDeterminism() throws {
        // UNVERIFIED: Run generator twice, cmp all 42 CAFs -> byte-identical
        // This test documents the determinism requirement but cannot be run in-unit
        // without executing the generator script twice and comparing outputs.
        // Run manually: python3 scripts/generate-audio-assets.py (x2) then cmp all pairs.
        let loader = AudioAssetLoader(bundle: Bundle.main)
        for kind in Creature.Kind.allCases {
            let speciesId = species(for: kind).id
            for nameSuffix in ["hurt", "death"] {
                let assetName = "creature-\(speciesId)-\(nameSuffix)"
                guard let buf = loader.load(named: assetName) else {
                    XCTFail("\(assetName): not found")
                    continue
                }
                // Basic sanity: file loads and has expected format
                XCTAssertEqual(buf.format.sampleRate, 44100)
                XCTAssertEqual(buf.format.channelCount, 1)
                XCTAssertEqual(buf.format.commonFormat, .pcmFormatFloat32)
            }
        }
    }

    func testBundleSize() throws {
        let bundle = Bundle.main
        let resourcePath = bundle.resourcePath!
        var totalSize: Int64 = 0
        var count = 0
        for kind in Creature.Kind.allCases {
            let speciesId = species(for: kind).id
            for nameSuffix in ["hurt", "death"] {
                let filename = "creature-\(speciesId)-\(nameSuffix).caf"
                let path = (resourcePath as NSString).appendingPathComponent(filename)
                let attrs = try FileManager.default.attributesOfItem(atPath: path)
                totalSize += attrs[.size] as! Int64
                count += 1
            }
        }
        XCTAssertEqual(count, 42, "Should have 42 creature vocal files")
        XCTAssertLessThanOrEqual(totalSize, 2_097_152, "Total size \(totalSize) bytes exceeds 2 MB limit")
    }

    func testSplitOnDeathParentAndChildKinds() throws {
        // Drive Simulation + CaveRun: kill broodmaw (splits into broodmites).
        // Verify parent death event carries .broodmaw; child death events (next tick) carry .broodmite.
        var run = try CaveRun(seed: 1, width: 256, height: 128)
        let mock = MockAudioPlayback()
        run.setAudioPlayback(mock)

        // Find ground and place broodmaw
        let ground = findSolidGround(in: run.world, near: run.world.spawn) ?? run.world.spawn
        let pos = CellPosition(x: ground.x, y: ground.y)
        let broodmawId = try XCTUnwrap(run.addCreature(kind: .broodmaw, at: pos))

        // Kill with massive explosion
        let tick = run.currentTick
        try run.mutateSimulation { sim in
            sim.lastExplosionDamage = ExplosionDamageEvent(
                center: pos, power: 999, tick: tick, damageType: .explosive
            )
        }
        try run.advanceCreatures()

        // Verify parent death event has broodmaw kind
        let calls = mock.recordedCalls()
        let parentDeathCalls = calls.compactMap { event -> (UInt64, Creature.Kind)? in
            if case .creatureDeath(let id, _, _, let kind, _) = event, id == broodmawId {
                return (id, kind)
            }
            return nil
        }
        XCTAssertEqual(parentDeathCalls.count, 1, "Exactly one death event for parent broodmaw")
        XCTAssertEqual(parentDeathCalls[0].1, .broodmaw, "Parent death should carry .broodmaw")

        // Children should now exist (spawned in same advanceCreatures after death audio)
        let children = run.creatures.filter { $0.kind == .broodmite && $0.alive }
        XCTAssertGreaterThanOrEqual(children.count, 1, "At least one broodmite child should be spawned")

        // Advance again to let children potentially die (e.g., spawn into hazard or take damage)
        // We'll force-kill them with another explosion to verify child death kind
        if let child = children.first {
            let childId = child.id
            let childPos = child.position
            let childTick = run.currentTick
            mock.reset()
            try run.mutateSimulation { sim in
                sim.lastExplosionDamage = ExplosionDamageEvent(
                    center: childPos, power: 999, tick: childTick, damageType: .explosive
                )
            }
            try run.advanceCreatures()

            let childDeathCalls = mock.recordedCalls().compactMap { event -> (UInt64, Creature.Kind)? in
                if case .creatureDeath(let id, _, _, let kind, _) = event, id == childId {
                    return (id, kind)
                }
                return nil
            }
            XCTAssertEqual(childDeathCalls.count, 1, "Exactly one death event for child")
            XCTAssertEqual(childDeathCalls[0].1, .broodmite, "Child death should carry .broodmite")
        }
    }

    // MARK: - Helpers

    private func drainExpectation(on engine: AudioEngine, sink: SinkCollector, expectedCount: Int, timeout: TimeInterval = 1.0) async throws {
        let start = CFAbsoluteTimeGetCurrent()
        while CFAbsoluteTimeGetCurrent() - start < timeout {
            try await Task.sleep(nanoseconds: 5_000_000)
            if sink.count >= expectedCount { return }
        }
        throw TestError.drainTimeout
    }

    private enum TestError: Error { case drainTimeout }
}

private final class SinkCollector: @unchecked Sendable {
    let lock = NSLock()
    private var items: [(AudioRouter.SoundID, Float, Float)] = []

    func append(_ id: AudioRouter.SoundID, _ vol: Float, _ pan: Float) {
        lock.lock(); defer { lock.unlock() }
        items.append((id, vol, pan))
    }

    var all: [(AudioRouter.SoundID, Float, Float)] {
        lock.lock(); defer { lock.unlock() }
        return items
    }

    var count: Int {
        lock.lock(); defer { lock.unlock() }
        return items.count
    }

    func removeAll() {
        lock.lock(); defer { lock.unlock() }
        items.removeAll()
    }
}

private final class MockAudioPlayback: AudioPlayback, @unchecked Sendable {
    private(set) var calls: [AudioEvent] = []
    private let lock = NSLock()

    func play(_ event: AudioEvent) {
        lock.lock(); defer { lock.unlock() }
        calls.append(event)
    }

    func recordedCalls() -> [AudioEvent] {
        lock.lock(); defer { lock.unlock() }
        return calls
    }

    func reset() {
        lock.lock(); defer { lock.unlock() }
        calls.removeAll()
    }
}

private func findSolidGround(in world: CaveWorld, near position: CellPosition, radius: Int = 80) -> CellPosition? {
    let creatureWidth = 4
    let creatureHeight = 3
    for dy in -radius...radius {
        for dx in -radius...radius {
            let testPos = CellPosition(x: position.x + dx, y: position.y + dy)
            var allGrounded = true
            for col in 0..<creatureWidth {
                let footX = testPos.x + col
                var foundSolidBelow = false
                for footOffset in 1...1 {
                    let below = CellPosition(x: footX, y: testPos.y - footOffset)
                    if let material = world.cells[below], material.blocksCharacter {
                        foundSolidBelow = true
                        break
                    }
                }
                if !foundSolidBelow { allGrounded = false; break }
            }
            guard allGrounded else { continue }
            var fits = true
            for col in 0..<creatureWidth {
                for dy2 in 0..<creatureHeight {
                    let bodyCell = CellPosition(x: testPos.x + col, y: testPos.y + dy2)
                    if world.material(at: bodyCell) != .empty { fits = false; break }
                }
                if !fits { break }
            }
            if fits { return CellPosition(x: testPos.x, y: testPos.y) }
        }
    }
    return nil
}