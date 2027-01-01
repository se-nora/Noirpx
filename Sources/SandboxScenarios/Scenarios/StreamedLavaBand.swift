import SimulationCore

extension SandboxScenario {
    /// A streamed run from band 6's gallery (Ember Shafts, lava primary): the
    /// character walks east along the gallery until a lava pocket of the band
    /// comes into the follow camera's view. Seed 3 shows lava in a 427-cell view
    /// at every tick and leaves the character unhurt. A 160-cell long edge shows
    /// it first at tick 144.
    static let streamedLavaBand = SandboxScenario(
        id: "streamed-lava-band",
        title: "Streamed lava band",
        summary: "The character walks east along band 6's gallery (Ember Shafts) in the streamed world until a lava pocket comes into view.",
        durationTicks: 174,
        durationRationale: "Lava first enters the 160-cell camera view at tick 144 of the walk east; 30 more ticks keep the lava on screen.",
        seed: 3,
        start: .gallery(band: 6),
        cameraLongEdgeCells: 160,
        inputs: [
            SandboxInput(tick: 0, action: .move(1)),
        ]
    )
}
