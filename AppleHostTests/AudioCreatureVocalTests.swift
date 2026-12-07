import XCTest
import AVFoundation
import Accelerate
@testable import SimulationCore
@testable import Noirpx

/// Tests for the per-species creature vocal assets, the init-built vocal
/// tables, their fallbacks, and playback that never reads a creature file.
final class AudioCreatureVocalTests: XCTestCase {

    private let center = CellPosition(x: 1, y: 2)

    /// Catalog id per kind, written out so a renamed id or a changed
    /// `species(for:)` mapping fails here instead of silently renaming files.
    private let expectedSpeciesIds: [Creature.Kind: String] = [
        .crawler: "crawler", .basher: "basher", .scuttler: "scuttler",
        .bounder: "bounder", .skitter: "skitter", .emberwing: "emberwing",
        .slimeskimmer: "slimeskimmer", .crystalstalker: "crystalstalker",
        .spitling: "spitling", .chargeshade: "chargeshade", .burstback: "burstback",
        .turretmoth: "turretmoth", .healmender: "healmender", .cowardmite: "cowardmite",
        .suicidegrub: "suicidegrub", .smallWorm: "smallworm", .largeWorm: "largeworm",
        .broodmaw: "broodmaw", .broodmite: "broodmite", .splitwing: "splitwing",
        .splitling: "splitling",
    ]

    /// Timbre families copied from `VOCAL_FAMILIES` in
    /// scripts/generate-audio-assets.py.
    private let vocalFamilies: [Creature.Kind: String] = [
        .smallWorm: "burrower", .largeWorm: "burrower",
        .basher: "armored", .crystalstalker: "armored", .turretmoth: "armored",
        .slimeskimmer: "swimmer",
        .crawler: "ground-fleshy", .scuttler: "ground-fleshy",
        .broodmaw: "ground-fleshy", .broodmite: "ground-fleshy",
        .bounder: "hopper", .skitter: "hopper",
        .chargeshade: "ground-soft", .cowardmite: "ground-soft",
        .suicidegrub: "ground-soft", .splitling: "ground-soft",
        .spitling: "flyer", .burstback: "flyer", .healmender: "flyer", .splitwing: "flyer",
        .emberwing: "elemental",
    ]

    private func makeEngine(assetLoader: AudioAssetLoading = AudioAssetLoader()) -> AudioEngine {
        AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()),
                    engineStartMode: .skipped,
                    assetLoader: assetLoader)
    }

    // MARK: - Bundled assets

    func testSpeciesFilesAreBundledInt16Mono44k() throws {
        var totalBytes: Int64 = 0
        for name in allSpeciesNames {
            guard let url = Bundle.main.url(forResource: name, withExtension: "caf") else {
                XCTFail("\(name).caf missing from the app bundle")
                continue
            }
            let file = try AVAudioFile(forReading: url)
            XCTAssertEqual(file.fileFormat.commonFormat, .pcmFormatInt16, "\(name): sample format")
            XCTAssertEqual(file.fileFormat.channelCount, 1, "\(name): channel count")
            XCTAssertEqual(file.fileFormat.sampleRate, 44100, "\(name): sample rate")
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            totalBytes += try XCTUnwrap(attributes[.size] as? NSNumber, "\(name): size").int64Value
        }
        XCTAssertLessThanOrEqual(totalBytes, 2_097_152, "42 creature vocals total \(totalBytes) bytes")
    }

    func testSpeciesVocalDurationsAndLevels() throws {
        for kind in Creature.Kind.allCases {
            var durations: [Bool: Double] = [:]
            for isHurt in [true, false] {
                let name = speciesName(kind, isHurt: isHurt)
                let (_, frames, samples) = try readAllSamples(name)
                let duration = Double(frames) / 44100
                durations[isHurt] = duration
                if isHurt {
                    XCTAssertGreaterThanOrEqual(duration, 0.08, "\(name): duration \(duration)s")
                    XCTAssertLessThanOrEqual(duration, 0.25, "\(name): duration \(duration)s")
                } else {
                    XCTAssertGreaterThanOrEqual(duration, 0.25, "\(name): duration \(duration)s")
                    XCTAssertLessThanOrEqual(duration, 0.60, "\(name): duration \(duration)s")
                }
                var peak: Float = 0
                vDSP_maxmgv(samples, 1, &peak, vDSP_Length(samples.count))
                var rms: Float = 0
                vDSP_rmsqv(samples, 1, &rms, vDSP_Length(samples.count))
                XCTAssertGreaterThanOrEqual(peak, 0.2, "\(name): peak \(peak)")
                XCTAssertLessThanOrEqual(peak, 0.9, "\(name): peak \(peak)")
                XCTAssertGreaterThanOrEqual(rms, 0.02, "\(name): RMS \(rms)")
            }
            let hurt = try XCTUnwrap(durations[true])
            let death = try XCTUnwrap(durations[false])
            XCTAssertGreaterThan(death, hurt, "\(kind): death \(death)s not longer than hurt \(hurt)s")
        }
    }

    func testSpeciesVocalsAreDistinguishable() throws {
        XCTAssertEqual(Set(vocalFamilies.keys), Set(Creature.Kind.allCases), "family table must cover every kind")
        let kinds = Creature.Kind.allCases
        for isHurt in [true, false] {
            let event = isHurt ? "hurt" : "death"
            var metrics: [Creature.Kind: VocalMetrics] = [:]
            for kind in kinds {
                metrics[kind] = try vocalMetrics(speciesName(kind, isHurt: isHurt))
            }
            for i in 0..<kinds.count {
                for j in (i + 1)..<kinds.count {
                    let a = kinds[i], b = kinds[j]
                    let ma = try XCTUnwrap(metrics[a]), mb = try XCTUnwrap(metrics[b])
                    let dur = relativeDifference(ma.duration, mb.duration)
                    let dom = relativeDifference(ma.dominant, mb.dominant)
                    let cent = relativeDifference(ma.centroid, mb.centroid)
                    let detail = "\(event) \(a) [\(ma)] vs \(b) [\(mb)]: rel dur \(dur), dom \(dom), cent \(cent)"
                    XCTAssertGreaterThanOrEqual(max(dur, dom, cent), 0.10, "under 10% apart: \(detail)")
                    TMPMARGIN.record(event: event, any: max(dur, dom, cent), cross: vocalFamilies[a] != vocalFamilies[b] ? max(dom, cent) : nil, pair: "\(a)/\(b)")
                    if vocalFamilies[a] != vocalFamilies[b] {
                        XCTAssertGreaterThanOrEqual(max(dom, cent), 0.20,
                            "families \(vocalFamilies[a]!) vs \(vocalFamilies[b]!) under 20% apart: \(detail)")
                    }
                }
            }
        }
    }

    // MARK: - Resolution and init-built tables

    func testEveryKindResolvesToItsSpeciesFile() throws {
        let engine = makeEngine()
        let tables = engine.creatureVocalTablesForTesting
        XCTAssertEqual(tables.fallbacks, [], "no creature vocal should fall back with the shipped bundle")
        let manifest = engine.manifest
        let engineFormat = engine.voiceBufferFormatForTesting
        for kind in Creature.Kind.allCases {
            let id = try XCTUnwrap(expectedSpeciesIds[kind], "\(kind): no expected id")
            for isHurt in [true, false] {
                let event = isHurt ? "hurt" : "death"
                let key = "\(isHurt ? "creatureHurt" : "creatureDeath")-\(id)"
                let expected = "creature-\(id)-\(event)"
                XCTAssertEqual(speciesName(kind, isHurt: isHurt), expected, "\(kind): species id")
                XCTAssertEqual(manifest[key], expected, "manifest \(key)")
                XCTAssertEqual(AudioEngine.resolveCreatureVocalAsset(kind: kind, isHurt: isHurt, manifest: manifest),
                               expected, "\(kind) \(event): resolved asset")
                let names = isHurt ? tables.hurtAssetNames : tables.deathAssetNames
                XCTAssertEqual(names[kind], expected, "\(kind) \(event): table asset name")

                let buffer = try XCTUnwrap((isHurt ? tables.hurt : tables.death)[kind], "\(kind) \(event): no buffer")
                XCTAssertEqual(buffer.format.commonFormat, engineFormat.commonFormat, "\(expected): sample format")
                XCTAssertEqual(buffer.format.sampleRate, engineFormat.sampleRate, "\(expected): sample rate")
                XCTAssertEqual(buffer.format.channelCount, engineFormat.channelCount, "\(expected): channels")
                XCTAssertEqual(buffer.format.isInterleaved, engineFormat.isInterleaved, "\(expected): interleaving")
                let url = try XCTUnwrap(Bundle.main.url(forResource: expected, withExtension: "caf"))
                let file = try AVAudioFile(forReading: url)
                XCTAssertEqual(buffer.frameLength, AVAudioFrameCount(file.length), "\(expected): frame count")

                let audioEvent: AudioEvent = isHurt
                    ? .creatureHurt(creatureId: 1, position: center, damage: 1, velocity: nil, kind: kind, tick: 1)
                    : .creatureDeath(creatureId: 1, position: center, velocity: nil, kind: kind, tick: 1)
                let played = engine.buffer(for: audioEvent, soundID: isHurt ? .creatureHurt : .creatureDeath)
                XCTAssertTrue(played === buffer, "\(kind) \(event): play path must use the table buffer")
            }
        }
    }

    func testResolveFallsBackToGenericThenBuiltin() {
        let partial = [
            "creatureHurt": "creature-hurt",
            "creatureDeath": "creature-death",
            "creatureHurt-crawler": "creature-crawler-hurt",
            // creatureDeath-crawler is missing.
        ]
        XCTAssertEqual(AudioEngine.resolveCreatureVocalAsset(kind: .crawler, isHurt: true, manifest: partial),
                       "creature-crawler-hurt")
        XCTAssertEqual(AudioEngine.resolveCreatureVocalAsset(kind: .crawler, isHurt: false, manifest: partial),
                       "creature-death", "missing species key falls back to the generic key")

        let empty: [String: String] = [:]
        XCTAssertEqual(AudioEngine.resolveCreatureVocalAsset(kind: .crawler, isHurt: true, manifest: empty),
                       "creature-hurt")
        XCTAssertEqual(AudioEngine.resolveCreatureVocalAsset(kind: .crawler, isHurt: false, manifest: empty),
                       "creature-death", "empty manifest falls back to the built-in names")
    }

    func testBuildTablesFallsBackForMissingKeyOrFile() throws {
        var manifest = AudioEngine.loadManifest()
        XCTAssertNotNil(manifest.removeValue(forKey: "creatureHurt-crawler"))
        let loader = StubAudioAssetLoader(missing: ["creature-basher-death"])
        let tables = AudioEngine.buildCreatureVocalTables(manifest: manifest, loader: loader)

        XCTAssertEqual(tables.hurtAssetNames[.crawler], "creature-hurt")
        XCTAssertNotNil(loader.buffer("creature-hurt"))
        XCTAssertTrue(tables.hurt[.crawler] === loader.buffer("creature-hurt"))
        XCTAssertEqual(tables.deathAssetNames[.basher], "creature-death")
        XCTAssertNotNil(loader.buffer("creature-death"))
        XCTAssertTrue(tables.death[.basher] === loader.buffer("creature-death"))
        XCTAssertEqual(tables.hurtAssetNames[.basher], "creature-basher-hurt")
        XCTAssertEqual(tables.deathAssetNames[.crawler], "creature-crawler-death")

        XCTAssertEqual(tables.fallbacks.count, 2, "\(tables.fallbacks)")
        XCTAssertEqual(tables.fallbacks.filter {
            $0.contains("creatureHurt-crawler") && $0.contains("missing manifest key")
        }.count, 1, "\(tables.fallbacks)")
        XCTAssertEqual(tables.fallbacks.filter {
            $0.contains("creatureDeath-basher") && $0.contains("creature-basher-death")
        }.count, 1, "\(tables.fallbacks)")
    }

    func testBuildTablesOmitsKindWhenGenericAlsoMissing() throws {
        let missing: Set<String> = ["creature-basher-death", "creature-death"]
        let tables = AudioEngine.buildCreatureVocalTables(manifest: AudioEngine.loadManifest(),
                                                          loader: StubAudioAssetLoader(missing: missing))
        XCTAssertNil(tables.death[.basher])
        XCTAssertNil(tables.deathAssetNames[.basher])
        XCTAssertNotNil(tables.death[.crawler])
        let deathLines = tables.fallbacks.filter { $0.contains("creatureDeath") }
        XCTAssertFalse(deathLines.isEmpty)
        for line in deathLines {
            XCTAssertTrue(line.contains("missing too, silent"), line)
        }
        XCTAssertEqual(deathLines.filter { $0.contains("creatureDeath-basher") }.count, 1, "\(deathLines)")

        let loader = StubAudioAssetLoader(missing: missing)
        let engine = makeEngine(assetLoader: loader)
        let event = AudioEvent.creatureDeath(creatureId: 1, position: center, velocity: nil, kind: .basher, tick: 1)
        XCTAssertNil(engine.buffer(for: event, soundID: .creatureDeath))
        for tick in UInt64(1)...3 {
            engine.play(.creatureDeath(creatureId: tick, position: center, velocity: nil, kind: .basher, tick: tick))
        }
        XCTAssertEqual(loader.count("creature-basher-death"), 1)
    }

    // MARK: - Playback reads no creature file

    func testPlayReadsNoCreatureFileAfterInit() {
        let loader = StubAudioAssetLoader(missing: [])
        let engine = makeEngine(assetLoader: loader)
        for name in allSpeciesNames {
            XCTAssertEqual(loader.count(name), 1, "\(name): loads at init")
        }
        var tick: UInt64 = 0
        for _ in 0..<3 {
            for (i, kind) in Creature.Kind.allCases.enumerated() {
                let position = CellPosition(x: 32 * i, y: 0)
                tick += 1
                engine.play(.creatureHurt(creatureId: 1, position: position, damage: 1, velocity: nil, kind: kind, tick: tick))
                tick += 1
                engine.play(.creatureDeath(creatureId: 1, position: position, velocity: nil, kind: kind, tick: tick))
            }
        }
        for name in allSpeciesNames {
            XCTAssertEqual(loader.count(name), 1, "\(name): play() must not load creature files")
        }
    }

    func testMissingSpeciesFileIsReadOnceAndFallsBack() {
        let loader = StubAudioAssetLoader(missing: ["creature-basher-death"])
        let engine = makeEngine(assetLoader: loader)
        XCTAssertEqual(loader.count("creature-basher-death"), 1)
        XCTAssertEqual(engine.creatureVocalTablesForTesting.deathAssetNames[.basher], "creature-death")
        for tick in UInt64(1)...3 {
            engine.play(.creatureDeath(creatureId: tick, position: center, velocity: nil, kind: .basher, tick: tick))
        }
        XCTAssertEqual(loader.count("creature-basher-death"), 1)
        let event = AudioEvent.creatureDeath(creatureId: 1, position: center, velocity: nil, kind: .basher, tick: 4)
        let buffer = engine.buffer(for: event, soundID: .creatureDeath)
        XCTAssertNotNil(buffer)
        XCTAssertTrue(buffer === loader.buffer("creature-death"))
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

    // MARK: - Helpers

    private var allSpeciesNames: [String] {
        Creature.Kind.allCases.flatMap { [speciesName($0, isHurt: true), speciesName($0, isHurt: false)] }
    }

    private func speciesName(_ kind: Creature.Kind, isHurt: Bool) -> String {
        "creature-\(species(for: kind).id)-\(isHurt ? "hurt" : "death")"
    }

    /// Every sample of a bundled CAF, read straight from the file in the
    /// processing format (float32), independent of `AudioAssetLoader`.
    private func readAllSamples(_ name: String) throws -> (fileFormat: AVAudioFormat, frames: Int, samples: [Float]) {
        let url = try XCTUnwrap(Bundle.main.url(forResource: name, withExtension: "caf"), "\(name).caf not bundled")
        let file = try AVAudioFile(forReading: url)
        let frameCount = Int(file.length)
        var samples: [Float] = []
        samples.reserveCapacity(frameCount)
        while samples.count < frameCount {
            let remaining = AVAudioFrameCount(frameCount - samples.count)
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: remaining))
            try file.read(into: buffer, frameCount: remaining)
            if buffer.frameLength == 0 { break }
            let channel = try XCTUnwrap(buffer.floatChannelData)[0]
            samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
        }
        XCTAssertEqual(samples.count, frameCount, "\(name): short read")
        return (file.fileFormat, frameCount, samples)
    }

    private struct VocalMetrics: CustomStringConvertible {
        let duration: Double
        let dominant: Double
        let centroid: Double

        var description: String {
            String(format: "dur %.4fs dom %.1fHz cent %.1fHz", duration, dominant, centroid)
        }
    }

    /// Duration, dominant frequency, and spectral centroid from a real FFT of
    /// the whole file zero-padded to 32768 samples.
    private func vocalMetrics(_ name: String) throws -> VocalMetrics {
        let log2n: vDSP_Length = 15
        let n = 1 << Int(log2n)
        let (_, frames, samples) = try readAllSamples(name)
        XCTAssertLessThanOrEqual(samples.count, n, "\(name): longer than the FFT window")
        var padded = [Float](repeating: 0, count: n)
        padded.replaceSubrange(0..<min(samples.count, n), with: samples.prefix(n))

        let setup = try XCTUnwrap(vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)), "FFT setup")
        defer { vDSP_destroy_fftsetup(setup) }
        var real = [Float](repeating: 0, count: n / 2)
        var imag = [Float](repeating: 0, count: n / 2)
        real.withUnsafeMutableBufferPointer { realPointer in
            imag.withUnsafeMutableBufferPointer { imagPointer in
                var split = DSPSplitComplex(realp: realPointer.baseAddress!, imagp: imagPointer.baseAddress!)
                padded.withUnsafeBytes { raw in
                    let complex = raw.bindMemory(to: DSPComplex.self)
                    vDSP_ctoz(complex.baseAddress!, 2, &split, 1, vDSP_Length(n / 2))
                }
                vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
            }
        }

        // Packed bin 0 holds DC and Nyquist; it is dropped.
        var maxMagnitude = 0.0
        var dominant = 0.0
        var weightedSum = 0.0
        var magnitudeSum = 0.0
        for k in 1..<(n / 2) {
            let magnitude = (Double(real[k]) * Double(real[k]) + Double(imag[k]) * Double(imag[k])).squareRoot()
            let frequency = Double(k) * 44100 / Double(n)
            if magnitude > maxMagnitude {
                maxMagnitude = magnitude
                dominant = frequency
            }
            weightedSum += frequency * magnitude
            magnitudeSum += magnitude
        }
        if magnitudeSum == 0 || maxMagnitude == 0 {
            XCTFail("\(name): empty spectrum")
        }
        let centroid = magnitudeSum > 0 ? weightedSum / magnitudeSum : 0
        return VocalMetrics(duration: Double(frames) / 44100, dominant: dominant, centroid: centroid)
    }

    private func relativeDifference(_ a: Double, _ b: Double) -> Double {
        let largest = max(a, b)
        return largest == 0 ? 0 : abs(a - b) / largest
    }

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

enum TMPMARGIN {
    nonisolated(unsafe) static var any: [String: (Double, String)] = [:]
    nonisolated(unsafe) static var cross: [String: (Double, String)] = [:]
    static func record(event: String, any a: Double, cross c: Double?, pair: String) {
        if a < (any[event]?.0 ?? .infinity) { any[event] = (a, pair) }
        if let c, c < (cross[event]?.0 ?? .infinity) { cross[event] = (c, pair) }
        print("TMPMARGIN \(event) any=\(any[event]!) cross=\(String(describing: cross[event]))")
    }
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

/// Counts every load by name and serves one non-silent float32 44.1 kHz mono
/// buffer per name (the same object on every call), or nil for missing names.
private final class StubAudioAssetLoader: AudioAssetLoading, @unchecked Sendable {
    private let lock = NSLock()
    private let missing: Set<String>
    private var counts: [String: Int] = [:]
    private var buffers: [String: AVAudioPCMBuffer] = [:]

    init(missing: Set<String>) {
        self.missing = missing
    }

    func load(named name: String) -> AVAudioPCMBuffer? {
        lock.lock(); defer { lock.unlock() }
        counts[name, default: 0] += 1
        return cachedBuffer(name)
    }

    func count(_ name: String) -> Int {
        lock.lock(); defer { lock.unlock() }
        return counts[name] ?? 0
    }

    /// The buffer `load(named:)` returns for `name`, without counting a load.
    func buffer(_ name: String) -> AVAudioPCMBuffer? {
        lock.lock(); defer { lock.unlock() }
        return cachedBuffer(name)
    }

    private func cachedBuffer(_ name: String) -> AVAudioPCMBuffer? {
        if missing.contains(name) { return nil }
        if let cached = buffers[name] { return cached }
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 64)!
        buffer.frameLength = 64
        let channel = buffer.floatChannelData![0]
        for i in 0..<64 { channel[i] = 0.25 }
        buffers[name] = buffer
        return buffer
    }
}
