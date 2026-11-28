/// Tests for the `CreatureSpecies` data-driven catalog.
///
/// Covers catalog uniqueness, field validity, crawler byte-identical migration,
/// five distinct spawnable species, and lookup by kind and by id.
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
            XCTAssertFalse(species.paletteKey.isEmpty, "paletteKey must not be empty")
        }
    }

    func testFifteenSpeciesSpawnable() {
        // 8 original + 7 new attack archetypes
        XCTAssertEqual(speciesCatalog.count, 15, "Expected 15 species, got \(speciesCatalog.count)")
        let crawler = species(id: "crawler")!
        let basher = species(id: "basher")!
        let scuttler = species(id: "scuttler")!
        let bounder = species(id: "bounder")!
        let skitter = species(id: "skitter")!
        let emberwing = species(id: "emberwing")!
        let slimeskimmer = species(id: "slimeskimmer")!
        let crystalstalker = species(id: "crystalstalker")!
        // New attack archetypes
        let spitling = species(id: "spitling")!
        let chargeshade = species(id: "chargeshade")!
        let burstback = species(id: "burstback")!
        let turretmoth = species(id: "turretmoth")!
        let healmender = species(id: "healmender")!
        let cowardmite = species(id: "cowardmite")!
        let suicidegrub = species(id: "suicidegrub")!

        // Verify distinct IDs and at least one distinguishing attribute per species.
        let speciesArray = [crawler, basher, scuttler, bounder, skitter, emberwing, slimeskimmer, crystalstalker,
                            spitling, chargeshade, burstback, turretmoth, healmender, cowardmite, suicidegrub]
        for i in 0..<speciesArray.count {
            for j in (i+1)..<speciesArray.count {
                XCTAssertNotEqual(speciesArray[i].id, speciesArray[j].id, "IDs must be unique")
            }
        }
        // Ground walkers vs hoppers: different movement modes.
        XCTAssertEqual(crawler.movementMode, .ground)
        XCTAssertEqual(basher.movementMode, .ground)
        XCTAssertEqual(scuttler.movementMode, .ground)
        XCTAssertEqual(bounder.movementMode, .hopper)
        XCTAssertEqual(skitter.movementMode, .hopper)
        // New species with distinct modes
        XCTAssertEqual(emberwing.movementMode, .flyer)
        XCTAssertEqual(slimeskimmer.movementMode, .swimmer)
        XCTAssertEqual(crystalstalker.movementMode, .climber)
        // New attack archetypes movement modes
        XCTAssertEqual(spitling.movementMode, .flyer)
        XCTAssertEqual(chargeshade.movementMode, .ground)
        XCTAssertEqual(burstback.movementMode, .flyer)
        XCTAssertEqual(turretmoth.movementMode, .ground)
        XCTAssertEqual(healmender.movementMode, .flyer)
        XCTAssertEqual(cowardmite.movementMode, .ground)
        XCTAssertEqual(suicidegrub.movementMode, .ground)
        // Hoppers have different sizes than ground walkers.
        XCTAssertNotEqual(bounder.width, crawler.width)
        XCTAssertNotEqual(skitter.width, crawler.width)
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
        XCTAssertEqual(crawler.movementMode, .ground)
        XCTAssertEqual(crawler.attackMode, .melee)
    }

    func testLookupByKindAndId() {
        for kind: Creature.Kind in [.crawler, .basher, .scuttler, .bounder, .skitter, .emberwing, .slimeskimmer, .crystalstalker, .spitling, .chargeshade, .burstback, .turretmoth, .healmender, .cowardmite, .suicidegrub] {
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
