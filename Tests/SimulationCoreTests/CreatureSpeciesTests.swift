/// Tests for the `CreatureSpecies` data-driven catalog.
///
/// Covers catalog uniqueness, field validity, crawler byte-identical migration,
/// three distinct spawnable species, and lookup by kind and by id.
@testable import SimulationCore
import XCTest

final class CreatureSpeciesTests: XCTestCase {
    func testCatalogHasUniqueIds() {
        let ids = speciesCatalog.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "Duplicate species ids found: \(ids)")
    }

    func testCatalogFieldsValid() {
        for species in speciesCatalog {
            XCTAssertGreaterThan(species.width, 0, "\(species.id): width must be positive")
            XCTAssertGreaterThan(species.height, 0, "\(species.id): height must be positive")
            XCTAssertGreaterThan(species.maxHealth, 0, "\(species.id): maxHealth must be positive")
            XCTAssertGreaterThan(species.moveInterval, 0, "\(species.id): moveInterval must be positive")
            XCTAssertGreaterThan(species.detectionRadius, 0, "\(species.id): detectionRadius must be positive")
            XCTAssertGreaterThan(species.loseInterestRadius, 0, "\(species.id): loseInterestRadius must be positive")
            XCTAssertGreaterThanOrEqual(species.contactDamage, 0, "\(species.id): contactDamage must be non-negative")
            XCTAssertGreaterThanOrEqual(species.materialDamageCooldown, 0, "\(species.id): materialDamageCooldown must be non-negative")
            XCTAssertGreaterThanOrEqual(species.explosionDamage, 0, "\(species.id): explosionDamage must be non-negative")
            XCTAssertGreaterThanOrEqual(species.projectileDamage, 0, "\(species.id): projectileDamage must be non-negative")
            XCTAssertGreaterThanOrEqual(species.bloodCellCount, 0, "\(species.id): bloodCellCount must be non-negative")
            XCTAssertGreaterThanOrEqual(species.goldDropCount, 0, "\(species.id): goldDropCount must be non-negative")
            XCTAssertFalse(species.id.isEmpty, "id must not be empty")
            XCTAssertFalse(species.movementMode.isEmpty, "movementMode must not be empty")
            XCTAssertFalse(species.paletteKey.isEmpty, "paletteKey must not be empty")
        }
    }

    func testThreeSpeciesSpawnable() {
        XCTAssertEqual(speciesCatalog.count, 3, "Expected 3 species, got \(speciesCatalog.count)")
        let crawler = species(id: "crawler")!
        let basher = species(id: "basher")!
        let scuttler = species(id: "scuttler")!

        // Each has distinct size, health, speed (moveInterval), detection, and loot.
        XCTAssertNotEqual(crawler.width, basher.width)
        XCTAssertNotEqual(crawler.width, scuttler.width)
        XCTAssertNotEqual(basher.width, scuttler.width)
        XCTAssertNotEqual(crawler.maxHealth, basher.maxHealth)
        XCTAssertNotEqual(crawler.maxHealth, scuttler.maxHealth)
        XCTAssertNotEqual(basher.maxHealth, scuttler.maxHealth)
        XCTAssertNotEqual(crawler.moveInterval, basher.moveInterval)
        XCTAssertNotEqual(crawler.moveInterval, scuttler.moveInterval)
        XCTAssertNotEqual(basher.moveInterval, scuttler.moveInterval)
        XCTAssertNotEqual(crawler.detectionRadius, basher.detectionRadius)
        XCTAssertNotEqual(crawler.detectionRadius, scuttler.detectionRadius)
        XCTAssertNotEqual(basher.detectionRadius, scuttler.detectionRadius)
        XCTAssertNotEqual(crawler.goldDropCount, basher.goldDropCount)
        XCTAssertNotEqual(crawler.goldDropCount, scuttler.goldDropCount)
        XCTAssertNotEqual(basher.goldDropCount, scuttler.goldDropCount)
    }

    func testCrawlerStatsByteIdentical() {
        let crawler = species(id: "crawler")!
        XCTAssertEqual(crawler.id, "crawler")
        XCTAssertEqual(crawler.width, 4)
        XCTAssertEqual(crawler.height, 3)
        XCTAssertEqual(crawler.maxHealth, 3)
        XCTAssertEqual(crawler.moveInterval, 6)
        XCTAssertEqual(crawler.detectionRadius, 30)
        XCTAssertEqual(crawler.loseInterestRadius, 45)
        XCTAssertEqual(crawler.contactDamage, 1)
        XCTAssertEqual(crawler.materialDamageCooldown, 30)
        XCTAssertEqual(crawler.explosionDamage, 2)
        XCTAssertEqual(crawler.projectileDamage, 1)
        XCTAssertEqual(crawler.bloodCellCount, 3)
        XCTAssertEqual(crawler.goldDropCount, 5)
        XCTAssertEqual(crawler.movementMode, "ground")
        XCTAssertEqual(crawler.attackMode, "contact")
    }

    func testLookupByKindAndId() {
        for kind: Creature.Kind in [.crawler, .basher, .scuttler] {
            let byKind = species(for: kind)
            let byId = species(id: kind.rawValue)
            XCTAssertNotNil(byId, "No species for id \(kind.rawValue)")
            XCTAssertEqual(byKind.id, byId!.id, "kind \(kind.rawValue) and id lookup disagree")
        }
        XCTAssertNil(species(id: "nonexistent"))
    }

    func testCreatureUsesCatalogForStats() {
        var crawler = Creature(id: 1, kind: .crawler, position: CellPosition(x: 0, y: 0))
        let species = species(for: .crawler)
        XCTAssertEqual(crawler.width, species.width)
        XCTAssertEqual(crawler.height, species.height)
        XCTAssertEqual(crawler.maxHealth, species.maxHealth)
        XCTAssertEqual(crawler.moveInterval, species.moveInterval)
        XCTAssertEqual(crawler.detectionRadius, species.detectionRadius)
        XCTAssertEqual(crawler.loseInterestRadius, species.loseInterestRadius)
        XCTAssertEqual(crawler.contactDamage, species.contactDamage)
        XCTAssertEqual(crawler.materialDamageCooldown, species.materialDamageCooldown)
        XCTAssertEqual(crawler.explosionDamage, species.explosionDamage)
        XCTAssertEqual(crawler.projectileDamage, species.projectileDamage)
        XCTAssertEqual(crawler.bloodCellCount, species.bloodCellCount)
        XCTAssertEqual(crawler.goldDropCount, species.goldDropCount)
    }
}
