import SimulationCore

extension SandboxScenario {
    /// A streamed run from the band 3 gallery: the character walks left to
    /// the generator's planned scuttler, which bites it at tick 56. The
    /// character stops, casts a firebolt at the scuttler at tick 58, and the
    /// scuttler loses a hit point at tick 63 and dies at tick 64.
    static let streamedCreatureEncounter = SandboxScenario(
        id: "streamed-creature-encounter",
        title: "Streamed creature encounter",
        summary: "In the band 3 gallery of the streamed world the character walks to a planned scuttler, is bitten, and kills it with a firebolt.",
        durationTicks: 70,
        durationRationale: "The character walks to the scuttler and is bitten for 6 HP at tick 56; the firebolt cast at tick 58 takes the scuttler from 2 to 1 HP at tick 63 and kills it at tick 64, and its death pose lasts the 6 ticks until the run removes it at tick 70.",
        seed: 10,
        start: .gallery(band: 3),
        cameraLongEdgeCells: 200,
        inputs: [
            SandboxInput(tick: 1, action: .move(-1)),
            SandboxInput(tick: 56, action: .move(0)),
            SandboxInput(tick: 58, action: .cast(spell: "firebolt", aim: CellPosition(x: 9_159, y: -14_868))),
        ],
        showsPlayerHealth: true
    )
}
