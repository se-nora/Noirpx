import SimulationCore

extension SandboxScenario {
    /// A streamed run from the band 6 gallery of seed 2: the character walks
    /// east toward the generator's planned spitling from tick 1, jumping at
    /// ticks 16 and 32. The spitling shoots at tick 23 and the shot hits the
    /// character at tick 41, taking 14 hit points. No creature is placed by
    /// the scenario.
    static let streamedRangedCreatureShot = SandboxScenario(
        id: "streamed-ranged-creature-shot",
        title: "Streamed ranged creature shot",
        summary: "In the band 6 gallery of the streamed world the character walks toward a planned spitling, which shoots, and the shot hits the character.",
        durationTicks: 47,
        durationRationale: "The character walks toward the spitling from tick 1; it shoots at tick 23 and the shot hits the character at tick 41, and six more ticks show the lowered health until tick 47.",
        seed: 2,
        start: .gallery(band: 6),
        cameraLongEdgeCells: 80,
        inputs: [
            SandboxInput(tick: 1, action: .move(1)),
            SandboxInput(tick: 16, action: .jump),
            SandboxInput(tick: 32, action: .jump),
        ],
        showsPlayerHealth: true
    )
}
