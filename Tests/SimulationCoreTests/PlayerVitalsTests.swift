import XCTest
@testable import SimulationCore

/// The shared player vitals rules: the fall curve, material contact rates and
/// threshold, damage order, and death. Numbers are pinned as literals so a rule
/// change shows here, not only in the runs that use it.
final class PlayerVitalsTests: XCTestCase {

    private let full = 100_000

    func testFallOf24CellsCostsNothing() {
        var vitals = PlayerVitals()
        vitals.applyFall(distanceCells: 24)
        XCTAssertEqual(vitals.healthThousandths, full)
        XCTAssertNil(vitals.lastDamageCause)
        XCTAssertEqual(vitals.outcome, .playing)
    }

    func testFallOf34CellsCostsTwoHitPointsAsFallDamage() {
        var vitals = PlayerVitals()
        vitals.applyFall(distanceCells: 34)
        XCTAssertEqual(vitals.healthThousandths, full - 2_000)
        XCTAssertEqual(vitals.health, 98)
        XCTAssertEqual(vitals.lastDamageCause, .fallDamage)
        XCTAssertNil(vitals.causeOfDeath)
    }

    func testLavaAndAcidRatesPerCell() {
        var lava = PlayerVitals()
        lava.applyMaterialContact((lava: 3, acid: 0, fire: 0))
        XCTAssertEqual(lava.healthThousandths, full - 3 * 142)
        XCTAssertEqual(lava.lastDamageCause, .lava)

        var acid = PlayerVitals()
        acid.applyMaterialContact((lava: 0, acid: 2, fire: 0))
        XCTAssertEqual(acid.healthThousandths, full - 2 * 236)
        XCTAssertEqual(acid.lastDamageCause, .acid)

        var both = PlayerVitals()
        both.applyMaterialContact((lava: 1, acid: 1, fire: 0))
        XCTAssertEqual(both.healthThousandths, full - 142 - 236)
    }

    func testSingleLavaOrAcidCellDoesNothing() {
        for cells in [(lava: 1, acid: 0, fire: 0), (lava: 0, acid: 1, fire: 0)] {
            var vitals = PlayerVitals()
            XCTAssertFalse(PlayerVitals.contactIsDamaging(cells))
            vitals.applyMaterialContact(cells)
            XCTAssertEqual(vitals, PlayerVitals(), "\(cells)")
        }
    }

    func testFireFlat33PerTickEvenAlone() {
        for fire in [1, 2, 5, 45] {
            var vitals = PlayerVitals()
            vitals.applyMaterialContact((lava: 0, acid: 0, fire: fire))
            XCTAssertEqual(vitals.healthThousandths, full - 33, "\(fire) fire cells")
            XCTAssertEqual(vitals.lastDamageCause, .fire)
        }
    }

    func testLavaPlusFireMeetsThreshold() {
        let cells = (lava: 1, acid: 0, fire: 1)
        XCTAssertTrue(PlayerVitals.contactIsDamaging(cells))
        var vitals = PlayerVitals()
        vitals.applyMaterialContact(cells)
        XCTAssertEqual(vitals.healthThousandths, full - 142 - 33)
        XCTAssertEqual(vitals.lastDamageCause, .fire)
    }

    func testDamageOrderLavaAcidFireSetsLastCause() {
        var lavaAcid = PlayerVitals()
        lavaAcid.applyMaterialContact((lava: 2, acid: 2, fire: 0))
        XCTAssertEqual(lavaAcid.lastDamageCause, .acid)

        var all = PlayerVitals()
        all.applyMaterialContact((lava: 2, acid: 2, fire: 1))
        XCTAssertEqual(all.healthThousandths, full - 2 * 142 - 2 * 236 - 33)
        XCTAssertEqual(all.lastDamageCause, .fire)

        // Lava lands first: it kills before acid or fire apply.
        var lethal = PlayerVitals(healthThousandths: 200)
        lethal.applyMaterialContact((lava: 2, acid: 2, fire: 1))
        XCTAssertEqual(lethal.outcome, .died)
        XCTAssertEqual(lethal.causeOfDeath, .lava)
        XCTAssertEqual(lethal.lastDamageCause, .lava)
        XCTAssertEqual(lethal.healthThousandths, 0)
    }

    func testLethalDamageKillsWithThatCauseAndFreezes() {
        var vitals = PlayerVitals(healthThousandths: 1_000)
        vitals.applyFall(distanceCells: 39)
        XCTAssertEqual(vitals.outcome, .died)
        XCTAssertEqual(vitals.causeOfDeath, .fallDamage)
        XCTAssertEqual(vitals.lastDamageCause, .fallDamage)
        XCTAssertEqual(vitals.healthThousandths, 0)
        XCTAssertEqual(vitals.health, 0)

        let dead = vitals
        vitals.applyMaterialContact((lava: 45, acid: 0, fire: 0))
        vitals.applyMaterialContact((lava: 0, acid: 0, fire: 3))
        vitals.applyFall(distanceCells: 300)
        vitals.damage(thousandths: 5_000, cause: .explosion)
        vitals.kill(cause: .fellBelowLimit)
        XCTAssertEqual(vitals, dead)
    }

    func testNoContactDoesNotDamageAfterLeavingHazard() {
        var vitals = PlayerVitals()
        vitals.applyMaterialContact((lava: 3, acid: 0, fire: 0))
        vitals.applyMaterialContact((lava: 3, acid: 0, fire: 0))
        XCTAssertEqual(vitals.healthThousandths, full - 2 * 3 * 142)
        let afterHazard = vitals
        for _ in 0..<3 {
            vitals.applyMaterialContact((lava: 0, acid: 0, fire: 0))
        }
        XCTAssertEqual(vitals, afterHazard)
        XCTAssertEqual(vitals.lastDamageCause, .lava)
    }

    func testDamageScaleHalfAgainRoundsUpAndSaturates() {
        XCTAssertEqual(PlayerVitals.DamageScale.halfAgain.scaled(1000), 1500)
        XCTAssertEqual(PlayerVitals.DamageScale.halfAgain.scaled(1), 2)
        XCTAssertEqual(PlayerVitals.DamageScale.halfAgain.scaled(.max), .max)
    }

    func testDamageScaleNormalIsIdentity() {
        for thousandths in [0, 1, 1000, Int.max] {
            XCTAssertEqual(PlayerVitals.DamageScale.normal.scaled(thousandths), thousandths)
        }
    }

    func testZeroAmountWithHalfAgainChangesNothing() {
        var vitals = PlayerVitals()
        vitals.damage(thousandths: 0, cause: .fire, scale: .halfAgain)
        vitals.applyFall(distanceCells: 24, scale: .halfAgain)
        XCTAssertNil(vitals.lastDamageCause)
        XCTAssertEqual(vitals, PlayerVitals())
    }

    func testKillTakesNoScaleAndCostsNoHealth() {
        var vitals = PlayerVitals()
        vitals.damage(thousandths: 1000, cause: .fire, scale: .halfAgain)
        vitals.kill(cause: .fellBelowLimit)
        XCTAssertEqual(vitals.healthThousandths, full - 1500)
        XCTAssertEqual(vitals.outcome, .died)
        XCTAssertEqual(vitals.causeOfDeath, .fellBelowLimit)
    }

    func testCaveRunSpellingsAreTheVitalsTypes() {
        let outcome: PlayerVitals.Outcome = CaveRun.Outcome.died
        let cause: PlayerVitals.DamageCause = CaveRun.DamageCause.fallDamage
        XCTAssertEqual(outcome, .died)
        XCTAssertEqual(cause.displayName, "fall")
        XCTAssertEqual(CaveRun.baseMaxHealth, PlayerVitals.baseMaxHealth)
        XCTAssertEqual(CaveRun.safeFallCells, 24)
    }
}
