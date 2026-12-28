/// Tests for the `CreatureSpecies` data-driven catalog.
///
/// Covers catalog uniqueness, field validity, crawler byte-identical migration,
/// seventeen distinct spawnable species (8 original + 7 attack archetypes + 2 burrowers),
/// and lookup by kind and by id.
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
            XCTAssertGreaterThanOrEqual(species.biteHitPoints, 0, "\(species.id): biteHitPoints must be non-negative")
            XCTAssertGreaterThanOrEqual(species.bitePauseTicks, 0, "\(species.id): bitePauseTicks must be non-negative")
            XCTAssertGreaterThanOrEqual(species.shotHitPoints, 0, "\(species.id): shotHitPoints must be non-negative")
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
        XCTAssertEqual(speciesCatalog.count, 24, "Expected 24 species (17 original + 4 splitters + 1 caster + 1 summoner + 1 minion), got \(speciesCatalog.count)")
        let crawler = species(id: "crawler")!
        let basher = species(id: "basher")!
        let scuttler = species(id: "scuttler")!
        let bounder = species(id: "bounder")!
        let skitter = species(id: "skitter")!
        let emberwing = species(id: "emberwing")!
        let slimeskimmer = species(id: "slimeskimmer")!
        let crystalstalker = species(id: "crystalstalker")!
        let spitling = species(id: "spitling")!
        let chargeshade = species(id: "chargeshade")!
        let burstback = species(id: "burstback")!
        let turretmoth = species(id: "turretmoth")!
        let healmender = species(id: "healmender")!
        let cowardmite = species(id: "cowardmite")!
        let suicidegrub = species(id: "suicidegrub")!

        // Verify distinct IDs and at least one distinguishing attribute per species.
        let speciesArray = [crawler, basher, scuttler, bounder, skitter, emberwing, slimeskimmer, crystalstalker, spitling, chargeshade, burstback, turretmoth, healmender, cowardmite, suicidegrub]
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
        // Attack archetype species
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
        XCTAssertEqual(crawler.biteHitPoints, 6)
        XCTAssertEqual(crawler.bitePauseTicks, 20)
        XCTAssertEqual(crawler.shotHitPoints, 7)
        XCTAssertEqual(crawler.materialDamageCooldown, 30)
        XCTAssertEqual(crawler.explosionDamage, 2)
        XCTAssertEqual(crawler.projectileDamage, 1)
        XCTAssertEqual(crawler.bloodCellCount, 3)
        XCTAssertEqual(crawler.goldDropCount, 5)
        XCTAssertEqual(crawler.movementMode, .ground)
        XCTAssertEqual(crawler.attackMode, .melee)
    }

    /// Player damage per creature kind: bite HP, ticks between bites, shot HP.
    func testDamageTableMatchesGoal() {
        let table: [Creature.Kind: [Int]] = [
            .crawler: [6, 20, 7], .basher: [14, 30, 14], .scuttler: [6, 20, 7], .bounder: [6, 20, 7],
            .skitter: [6, 20, 7], .emberwing: [6, 20, 7], .slimeskimmer: [6, 20, 7],
            .crystalstalker: [14, 30, 7], .spitling: [0, 0, 14], .chargeshade: [14, 30, 0],
            .burstback: [0, 0, 7], .turretmoth: [0, 0, 14], .healmender: [0, 0, 0],
            .cowardmite: [0, 0, 0], .suicidegrub: [0, 0, 0], .smallWorm: [6, 20, 0],
            .largeWorm: [17, 30, 0], .broodmaw: [14, 30, 0], .broodmite: [6, 20, 0],
            .splitwing: [6, 20, 0], .splitling: [0, 0, 0], .hexmage: [0, 0, 7],
            .summoner: [0, 0, 0], .minion: [6, 20, 0]
        ]
        for kind in Creature.Kind.allCases {
            let entry = species(for: kind)
            XCTAssertEqual([entry.biteHitPoints, entry.bitePauseTicks, entry.shotHitPoints], table[kind], kind.rawValue)
        }
    }

    /// Player shot damage is `shotHitPoints` alone, so no creature blueprint may carry a bonus.
    func testCreatureBlueprintsHaveNoDamageBonus() throws {
        for kind in Creature.Kind.allCases {
            guard let id = species(for: kind).projectileBlueprintId else { continue }
            let blueprint = try XCTUnwrap(RecipeRegistry.blueprintById[id], kind.rawValue)
            XCTAssertEqual(blueprint.damageBonus, 0, kind.rawValue)
        }
    }

    func testLookupByKindAndId() {
        for kind: Creature.Kind in [.crawler, .basher, .scuttler, .bounder, .skitter, .emberwing, .slimeskimmer, .crystalstalker] {
            let byKind = species(for: kind)
            let byId = species(id: kind.rawValue)
            XCTAssertNotNil(byId, "No species for id \(kind.rawValue)")
            XCTAssertEqual(byKind.id, byId!.id, "kind \(kind.rawValue) and id lookup disagree")
        }
        XCTAssertNil(species(id: "nonexistent"))
    }

    func testCreatureUsesCatalogForStats() {
        let crawler = Creature(id: 1, kind: .crawler, position: CellPosition(x: 0, y: 0))
        let species = species(for: .crawler)
        XCTAssertEqual(crawler.width, species.width)
        XCTAssertEqual(crawler.height, species.height)
        XCTAssertEqual(crawler.maxHealth, species.maxHealth)
        XCTAssertEqual(crawler.moveInterval, species.moveInterval)
        XCTAssertEqual(crawler.detectionRadius, species.detectionRadius)
        XCTAssertEqual(crawler.loseInterestRadius, species.loseInterestRadius)
        XCTAssertEqual(crawler.materialDamageCooldown, species.materialDamageCooldown)
        XCTAssertEqual(crawler.explosionDamage, species.explosionDamage)
        XCTAssertEqual(crawler.projectileDamage, species.projectileDamage)
        XCTAssertEqual(crawler.bloodCellCount, species.bloodCellCount)
        XCTAssertEqual(crawler.goldDropCount, species.goldDropCount)
    }
}
