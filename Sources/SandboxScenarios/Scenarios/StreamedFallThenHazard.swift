import SimulationCore

extension SandboxScenario {
    /// A streamed run from the band 2 gallery (seed 26): the character walks
    /// west, drops 47 cells and loses 4 HP on landing at tick 187, walks on,
    /// jumps up a step from tick 210, is bitten by a planned creature at tick
    /// 357 for 6 HP, and ends the time box alive with 90 HP. The generated
    /// galleries of seeds 1...64 hold no walk that lands such a fall and then
    /// reaches lava, acid or fire, so the second hit is a creature's.
    static let streamedFallThenHazard = SandboxScenario(
        id: "streamed-fall-then-hazard",
        title: "Streamed fall, then a bite",
        summary: "In the band 2 gallery of the streamed world the character walks west, takes fall damage on landing, jumps up a step, and is bitten by a creature, with the health readout dropping twice.",
        durationTicks: 387,
        durationRationale: "The character falls 47 cells and lands at tick 187, losing 4 HP; a planned creature bites it for 6 HP at tick 357; 30 more ticks hold the hurt character, still alive at 90 HP.",
        seed: 26,
        start: .gallery(band: 2),
        cameraLongEdgeCells: 160,
        inputs: [
            SandboxInput(tick: 0, action: .move(-1)),
            SandboxInput(tick: 210, action: .jump),
        ],
        showsPlayerHealth: true
    )
}
