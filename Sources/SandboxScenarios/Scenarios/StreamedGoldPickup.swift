import SimulationCore

extension SandboxScenario {
    /// A streamed run from the band 3 gallery: the character walks left
    /// toward the generator's planned scuttler, stops short of it at tick 32
    /// and casts a firebolt at tick 34. The scuttler dies at tick 62 and drops
    /// its gold, and the character walks over from tick 66 and collects it at
    /// tick 89.
    static let streamedGoldPickup = SandboxScenario(
        id: "streamed-gold-pickup",
        title: "Streamed gold pickup",
        summary: "In the band 3 gallery of the streamed world the character kills a planned scuttler with a firebolt and walks over to collect its gold.",
        durationTicks: 96,
        durationRationale: "The character stops at tick 32 and casts a firebolt at tick 34; the scuttler goes from 2 to 1 HP at tick 61 and dies at tick 62, dropping 3 gold; the character walks over from tick 66 and collects it at tick 89, and the run ends at tick 96 with the new total on the readout.",
        seed: 10,
        start: .gallery(band: 3),
        cameraLongEdgeCells: 200,
        inputs: [
            SandboxInput(tick: 1, action: .move(-1)),
            SandboxInput(tick: 32, action: .move(0)),
            SandboxInput(tick: 34, action: .cast(spell: "firebolt", aim: CellPosition(x: 9_159, y: -14_868))),
            SandboxInput(tick: 66, action: .move(-1)),
        ],
        showsPlayerHealth: true
    )
}
