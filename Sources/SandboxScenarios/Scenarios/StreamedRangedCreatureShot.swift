import SimulationCore

extension SandboxScenario {
    /// A streamed run from the band 6 gallery of seed 2: the character walks
    /// east toward the generator's planned spitling from tick 1 and stops at
    /// tick 37. The spitling's first shot, at tick 26, misses; its second, at
    /// tick 59, hits the character at tick 78, taking 14 hit points. No
    /// creature is placed by the scenario.
    static let streamedRangedCreatureShot = SandboxScenario(
        id: "streamed-ranged-creature-shot",
        title: "Streamed ranged creature shot",
        summary: "In the band 6 gallery of the streamed world the character walks toward a planned spitling, which shoots twice, and the second shot hits the character.",
        durationTicks: 84,
        durationRationale: "The character walks toward the spitling from tick 1; it shoots at tick 26 and misses, the character stops at tick 37, the second shot leaves at tick 59 and hits the character at tick 78, and six more ticks show the lowered health until tick 84.",
        seed: 2,
        start: .gallery(band: 6),
        cameraLongEdgeCells: 80,
        inputs: [
            SandboxInput(tick: 1, action: .move(1)),
            SandboxInput(tick: 37, action: .move(0)),
        ],
        showsPlayerHealth: true
    )
}
