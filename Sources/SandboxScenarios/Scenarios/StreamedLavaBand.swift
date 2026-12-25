import SimulationCore

extension SandboxScenario {
    /// A streamed run from band 6's gallery (Ember Shafts, lava primary): the
    /// character walks east along the gallery until a lava pocket of the band
    /// comes into the follow camera's view. Seed 3 is the first seed that
    /// shows lava in a 509-cell view and leaves the character unhurt: seeds 1
    /// and 2 also show it from the first tick, but a fall hurts seed 1's
    /// character at tick 40 and a generated spitling's shot hurts seed 2's at
    /// tick 47. A 160-cell long edge shows it first at tick 142.
    static let streamedLavaBand = SandboxScenario(
        id: "streamed-lava-band",
        title: "Streamed lava band",
        summary: "The character walks east along band 6's gallery (Ember Shafts) in the streamed world until a lava pocket comes into view.",
        durationTicks: 172,
        durationRationale: "Lava first enters the 160-cell camera view at tick 142 of the walk east; 30 more ticks keep the lava on screen.",
        seed: 3,
        start: .gallery(band: 6),
        cameraLongEdgeCells: 160,
        inputs: [
            SandboxInput(tick: 0, action: .move(1)),
        ]
    )
}
