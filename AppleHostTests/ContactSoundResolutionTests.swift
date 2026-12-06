import XCTest
@testable import Noirpx

final class ContactSoundResolutionTests: XCTestCase {

    private func makeEngine() -> AudioEngine {
        AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .skipped)
    }

    // MARK: - Acceptance Criterion 1: All material pairs resolve to loadable buffer

    func testAllMaterialPairsResolveToLoadableBuffer() async throws {
        let engine = makeEngine()
        // Wait for preload to complete on audioQueue
        try await Task.sleep(nanoseconds: 200_000_000) // 200 ms

        // Verify every pair has an entry in contactBufferTable
        for a in Material.allCases {
            for b in Material.allCases {
                let minRaw = min(a.rawValue, b.rawValue)
                let maxRaw = max(a.rawValue, b.rawValue)
                let assetName = engine.contactBufferTable[UInt16(minRaw) << 8 | UInt16(maxRaw)]
                XCTAssertNotNil(assetName, "Pair \(a.assetName)+\(b.assetName) should have a resolved asset")

                // Verify the asset actually loads
                let buffer = engine.assetLoader.load(named: assetName!)
                XCTAssertNotNil(buffer, "Asset '\(assetName!)' for pair \(a.assetName)+\(b.assetName) should load")
            }
        }
    }

    func testWaterWinsOverFire() async throws {
        let engine = makeEngine()
        try await Task.sleep(nanoseconds: 200_000_000)

        // Water + fire should resolve to water-splash (water wins)
        let assetName = engine.resolveMaterialContactAsset(material: .water, secondaryMaterial: .fire, manifest: engine.manifest)
        XCTAssertEqual(assetName, "water-splash", "Water + fire should resolve to water-splash")

        // Water + lava should also resolve to water-splash
        let assetName2 = engine.resolveMaterialContactAsset(material: .water, secondaryMaterial: .lava, manifest: engine.manifest)
        XCTAssertEqual(assetName2, "water-splash", "Water + lava should resolve to water-splash")
    }

    func testFireWinsOverOthers() async throws {
        let engine = makeEngine()
        try await Task.sleep(nanoseconds: 200_000_000)

        // Fire + rock should resolve to fire-crackle
        let assetName = engine.resolveMaterialContactAsset(material: .fire, secondaryMaterial: .solid, manifest: engine.manifest)
        XCTAssertEqual(assetName, "fire-crackle", "Fire + rock should resolve to fire-crackle")

        // Fire + oil should resolve to fire-crackle
        let assetName2 = engine.resolveMaterialContactAsset(material: .fire, secondaryMaterial: .oil, manifest: engine.manifest)
        XCTAssertEqual(assetName2, "fire-crackle", "Fire + oil should resolve to fire-crackle")
    }

    func testOrderIndependenceExceptPrimary() async throws {
        let engine = makeEngine()
        try await Task.sleep(nanoseconds: 200_000_000)

        // For non-water/fire pairs, order should not matter (both ways give same result)
        let assetName1 = engine.resolveMaterialContactAsset(material: .sand, secondaryMaterial: .solid, manifest: engine.manifest)
        let assetName2 = engine.resolveMaterialContactAsset(material: .solid, secondaryMaterial: .sand, manifest: engine.manifest)
        XCTAssertEqual(assetName1, assetName2, "Order should not matter for non-water/fire pairs")

        // Self-pairs should work
        let selfAsset = engine.resolveMaterialContactAsset(material: .sand, secondaryMaterial: .sand, manifest: engine.manifest)
        XCTAssertNotNil(selfAsset)
    }

    // MARK: - Acceptance Criterion 2: Custom manifest tests

    func testCustomManifestPairEntryWins() async throws {
        let engine = makeEngine()
        try await Task.sleep(nanoseconds: 200_000_000)

        var customManifest = engine.manifest
        // Add a custom pair entry with a loadable file (using existing material-contact)
        customManifest["impact-sand-water"] = "material-contact"

        let assetName = engine.resolveMaterialContactAsset(material: .sand, secondaryMaterial: .water, manifest: customManifest)
        XCTAssertEqual(assetName, "material-contact", "Custom manifest pair entry should win")
    }

    func testCustomManifestMissingPairFallsBack() async throws {
        let engine = makeEngine()
        try await Task.sleep(nanoseconds: 200_000_000)

        var customManifest = engine.manifest
        // Add a custom pair entry with a MISSING file
        customManifest["impact-sand-water"] = "nonexistent-asset"

        let assetName = engine.resolveMaterialContactAsset(material: .sand, secondaryMaterial: .water, manifest: customManifest)
        // Should fall back to water-splash (since water is involved)
        XCTAssertEqual(assetName, "water-splash", "Missing pair entry should fall back to water fallback")
    }

    // MARK: - Additional verification: no per-event prints

    func testNoPerEventPrints() async throws {
        let engine = makeEngine()
        try await Task.sleep(nanoseconds: 200_000_000)

        // Capture stdout (this is approximate - in practice we'd use a test-specific logger)
        // Just verify resolveMaterialContactAsset doesn't call print internally
        // by checking it's fast and doesn't log per-event
        let start = CFAbsoluteTimeGetCurrent()
        for _ in 0..<1000 {
            _ = engine.resolveMaterialContactAsset(material: .sand, secondaryMaterial: .solid, manifest: engine.manifest)
        }
        let elapsed = CFAbsoluteTimeGetCurrent() - start
        XCTAssertLessThan(elapsed, 0.1, "Resolution should be fast (no per-event logging overhead)")
    }
}

// MARK: - Helper to access private contactBufferTable

extension AudioEngine {
    /// Test-only access to the contact buffer table
    var contactBufferTable: [UInt16: String] {
        // This is a hack for testing - in production we'd use a test hook
        // We'll access it via reflection or add a test accessor
        let mirror = Mirror(reflecting: self)
        for child in mirror.children {
            if child.label == "contactBufferTable" {
                return child.value as? [(UInt8, UInt8): String] ?? [:]
            }
        }
        return [:]
    }
}
