import SimulationCore

extension SandboxScenario {
    /// A streamed run from the band 2 gallery (seed 26): the character walks
    /// west, drops 47 cells and loses 4 HP on landing at tick 185, walks on
    /// and is bitten by a planned creature at tick 358 for 6 HP, and ends the
    /// time box alive with 90 HP. The first walk found by a search of seeds
    /// 1...64 over band 3, band 1 and band 2 in turn: no seed of gallery bands
    /// 5 to 7 or of the 1,000 to 3,000 deep corridors lands a fall and then
    /// reaches lava, acid or fire, so the second hit is a creature's.
    static let streamedFallThenHazard = SandboxScenario(
        id: "streamed-fall-then-hazard",
        title: "Streamed fall, then a bite",
        summary: "In the band 2 gallery of the streamed world the character walks west, takes fall damage on landing, and is bitten by a creature, with the health readout dropping twice.",
        durationTicks: 388,
        durationRationale: "The character falls 47 cells and lands at tick 185, losing 4 HP; a planned creature bites it for 6 HP at tick 358; 30 more ticks hold the hurt character, still alive at 90 HP.",
        seed: 26,
        start: .gallery(band: 2),
        cameraLongEdgeCells: 160,
        inputs: [
            SandboxInput(tick: 0, action: .move(-1)),
        ],
        showsPlayerHealth: true
    )
}
