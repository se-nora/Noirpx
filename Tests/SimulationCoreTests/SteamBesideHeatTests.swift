import XCTest
@testable import SimulationCore

/// Steam that has begun to condense takes its latent heat back from something
/// hotter than its condensation point (`ThermalExchangeRules.reheatTransfer`).
final class SteamBesideHeatTests: XCTestCase {
    private let edge = ThermalCellState.temperature(celsius: 100)

    private func row(_ material: Material) -> ThermalProperties {
        ThermalPropertyTable.rows[Int(material.rawValue)]
    }

    /// Energy that condensing steam gets from `source` in a turn, checked to be
    /// the same with the two cells in the other order.
    private func gain(latentHeat: Int16, from source: Material, celsius: Int, ambient: Int = 20) -> Int {
        let ambient = ThermalCellState.temperature(celsius: ambient)
        let steam = ThermalCellState(temperature: edge, latentHeat: latentHeat)
        let hot = ThermalCellState(temperature: ThermalCellState.temperature(celsius: celsius))
        let given = ThermalExchangeRules.pairTransfer(hot, row(source), ambient: ambient,
                                                      steam, row(.steam), ambient: ambient)
        XCTAssertEqual(ThermalExchangeRules.pairTransfer(steam, row(.steam), ambient: ambient,
                                                         hot, row(source), ambient: ambient), -given)
        return given
    }

    func testCondensingSteamTakesBackWhatItLacksFromLava() {
        XCTAssertEqual(gain(latentHeat: -11, from: .lava, celsius: 1_000), 11)
        XCTAssertEqual(gain(latentHeat: -400, from: .lava, celsius: 1_000), ThermalExchangeRules.largestTransfer)
        XCTAssertEqual(gain(latentHeat: -400, from: .solid, celsius: 101), 2, "a barely hotter neighbour gives little")
    }

    /// The edge is a real temperature: a warm level does not move it.
    func testTheRateDoesNotDependOnTheAmbientTemperature() {
        for ambient in [-5, 12, 20, 35] {
            XCTAssertEqual(gain(latentHeat: -400, from: .solid, celsius: 200, ambient: ambient),
                           ThermalExchangeRules.largestTransfer, "\(ambient)")
        }
    }

    func testOtherPairsKeepTheLowRateOfSteam() {
        XCTAssertLessThanOrEqual(gain(latentHeat: -400, from: .steam, celsius: 250), 1, "steam beside steam")
        XCTAssertLessThanOrEqual(gain(latentHeat: 0, from: .lava, celsius: 1_000), 1, "steam that lost nothing")
        XCTAssertLessThanOrEqual(gain(latentHeat: -400, from: .solid, celsius: 100), 0, "nothing hotter than the edge")
        XCTAssertLessThan(gain(latentHeat: -400, from: .water, celsius: 20), 0, "steam still warms cold water")
    }

    /// The pocket stays steam while its lava lives; without the rule it condensed
    /// after about 160 ticks and the lava boiled it again on the next one.
    func testTrappedSteamStaysSteamBesideLava() throws {
        var simulation = Simulation(seed: 1)
        for x in 9...13 { for y in 9...11 { simulation.set(.solid, at: CellPosition(x: x, y: y)) } }
        for x in 10...11 { simulation.set(.lava, at: CellPosition(x: x, y: 10)) }
        let pocket = CellPosition(x: 12, y: 10)
        simulation.set(.water, at: pocket)
        var boiledAt: Int?
        for tick in 1...900 {
            try simulation.advance()
            guard simulation.material(at: CellPosition(x: 11, y: 10)) == .lava else {
                return XCTFail("the lava hardened at tick \(tick)")
            }
            if boiledAt == nil, simulation.material(at: pocket) == .steam { boiledAt = tick }
            guard boiledAt == nil || simulation.material(at: pocket) == .steam else {
                return XCTFail("condensed at tick \(tick), boiled at \(boiledAt ?? 0)")
            }
        }
        XCTAssertNotNil(boiledAt)
        XCTAssertEqual(simulation.phaseChangeCounts.condensed, 0)
    }
}
