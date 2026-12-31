@testable import SandboxScenarios
import SimulationCore
import XCTest

/// What the thermal scenarios advertise, inside their time boxes, including
/// what must not happen.
final class ThermalScenarioTests: XCTestCase {
    private struct Frame {
        let tick: Int
        let snapshot: SimulationSnapshot
        let changes: PhaseChangeCounts

        func count(_ material: Material, x: ClosedRange<Int>, y: ClosedRange<Int>) throws -> Int {
            var total = 0
            for row in y {
                for column in x where try snapshot.material(at: CellPosition(x: column, y: row)) == material {
                    total += 1
                }
            }
            return total
        }
    }

    private func play(_ scenario: SandboxScenario, _ observe: (Frame) throws -> Void) throws {
        var runner = try SandboxRunner(scenario: scenario)
        var tick = 0
        while !runner.isFinished {
            try runner.step()
            tick += 1
            try observe(Frame(tick: tick, snapshot: runner.run.simulation.snapshot,
                          changes: runner.run.simulation.phaseChangeCounts))
        }
    }

    private let wide = 1...38

    func testLavaCrustBoilsCondensesAndHardens() throws {
        var poured = false
        var firstSteam: Int?, hardened: Int?, condensed: Int?, steamGone: Int?
        var rock = 0, lava = 0
        try play(.thermalLavaCrust) { frame in
            let inside = try frame.count(.lava, x: 10...27, y: 3...26)
            poured = poured || inside > 0
            let steam = try frame.count(.steam, x: wide, y: 1...26)
            if steam > 0, firstSteam == nil { firstSteam = frame.tick }
            if poured, inside == 0, hardened == nil { hardened = frame.tick }
            if frame.changes.condensed > 0, condensed == nil { condensed = frame.tick }
            if firstSteam != nil, steam == 0, steamGone == nil { steamGone = frame.tick }
            rock = try frame.count(.solid, x: 10...27, y: 3...20)
            lava = inside
        }
        XCTAssertNotNil(firstSteam)
        XCTAssertNotNil(condensed)
        XCTAssertNotNil(steamGone)
        XCTAssertEqual(lava, 0)
        XCTAssertEqual(rock, 9, "every poured lava cell is rock")
    }

    func testOneIceCellHardensNothingAndMuchIceHardensEveryLavaCell() throws {
        var iceGone: Int?, hardened: Int?
        var leftRock = 0, leftLava = 0, rightRock = 0, rightLava = 0
        try play(.thermalIceOnLava) { frame in
            if try frame.count(.ice, x: 9...14, y: 3...27) == 0, iceGone == nil { iceGone = frame.tick }
            leftRock = max(leftRock, try frame.count(.solid, x: 9...14, y: 3...27))
            leftLava = try frame.count(.lava, x: 9...14, y: 3...27)
            rightRock = try frame.count(.solid, x: 19...25, y: 3...27)
            rightLava = try frame.count(.lava, x: 19...25, y: 3...27)
            if rightLava == 0, hardened == nil { hardened = frame.tick }
        }
        XCTAssertNotNil(iceGone)
        XCTAssertEqual(leftRock, 0)
        XCTAssertEqual(leftLava, 3)
        XCTAssertEqual(rightLava, 0)
        XCTAssertEqual(rightRock, 3)
    }

    func testLittleIceMeltsAndMuchColdIceFreezesWater() throws {
        var melted: Int?, frozen: Int?
        var leftFrozen = 0, rightWater = 0
        try play(.thermalIceInWater) { frame in
            let leftIce = try frame.count(.ice, x: 9...16, y: 3...22)
            if leftIce == 0, melted == nil { melted = frame.tick }
            if melted != nil { leftFrozen = max(leftFrozen, leftIce) }
            rightWater = try frame.count(.water, x: 24...31, y: 3...14)
            if rightWater == 0, frozen == nil { frozen = frame.tick }
        }
        XCTAssertNotNil(melted)
        XCTAssertEqual(leftFrozen, 0, "nothing freezes in the warm pool")
        XCTAssertNotNil(frozen)
        XCTAssertEqual(rightWater, 0)
    }

    func testOneFlameBoilsFourCellsAndLeavesTheWoodUnlit() throws {
        var firstSteam: Int?, flameGone: Int?, allCondensed: Int?
        var mostSteam = 0, fewestWood = 7, woodFire = 0, boils = 0, condensed = 0, lastSteam = 0
        try play(.thermalFireAndWater) { frame in
            let steam = try frame.count(.steam, x: 1...30, y: 1...14)
            let fire = try frame.count(.fire, x: 1...30, y: 1...14)
            if steam > 0, firstSteam == nil { firstSteam = frame.tick }
            if firstSteam != nil, fire == 0, flameGone == nil { flameGone = frame.tick }
            mostSteam = max(mostSteam, steam)
            fewestWood = min(fewestWood, try frame.count(.wood, x: 13...19, y: 11...11))
            woodFire = max(woodFire, try frame.count(.fire, x: 1...30, y: 7...14))
            boils = frame.changes.quenched
            condensed = frame.changes.condensed
            if condensed == 4, allCondensed == nil { allCondensed = frame.tick }
            lastSteam = steam
        }
        XCTAssertNotNil(flameGone)
        XCTAssertEqual(mostSteam, 4)
        XCTAssertEqual(boils, 4)
        XCTAssertEqual(fewestWood, 7)
        XCTAssertEqual(woodFire, 0)
        XCTAssertEqual(condensed, 4)
        XCTAssertEqual(lastSteam, 0)
    }

    func testFrozenVaultFreezesOnlyThePoolTouchingIce() throws {
        var frozen: Int?
        var rightWater = 0, rightIce = 0
        try play(.thermalFrozenVault) { frame in
            if try frame.count(.water, x: 9...12, y: 3...4) == 0, frozen == nil { frozen = frame.tick }
            rightWater = try frame.count(.water, x: 19...22, y: 3...4)
            rightIce = max(rightIce, try frame.count(.ice, x: 19...22, y: 3...4))
        }
        XCTAssertNotNil(frozen)
        XCTAssertEqual(rightWater, 4)
        XCTAssertEqual(rightIce, 0)
    }

    func testEmberShaftsMeltTheIceAndFreezeNothing() throws {
        var melted: Int?
        var changes: PhaseChangeCounts?
        var rightWater = 0
        try play(.thermalEmberShafts) { frame in
            if try frame.count(.ice, x: 9...22, y: 3...6) == 0, melted == nil { melted = frame.tick }
            rightWater = try frame.count(.water, x: 19...22, y: 3...4)
            changes = frame.changes
        }
        XCTAssertNotNil(melted)
        XCTAssertEqual(changes?.melted, 2)
        XCTAssertEqual(changes?.frozen, 0)
        XCTAssertEqual(rightWater, 4)
    }

    func testVaultAndShaftsDifferOnlyInTemperature() throws {
        guard case let .cave(vault) = SandboxScenario.thermalFrozenVault.world,
              case let .cave(shafts) = SandboxScenario.thermalEmberShafts.world else {
            return XCTFail("cave scenarios expected")
        }
        XCTAssertEqual(vault.layout, shafts.layout)
        XCTAssertEqual(vault.camera, shafts.camera)
        XCTAssertEqual(vault.ambientCelsius, -5)
        XCTAssertEqual(shafts.ambientCelsius, 35)
    }
}
