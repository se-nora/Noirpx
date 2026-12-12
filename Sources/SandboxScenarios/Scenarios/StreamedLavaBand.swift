import SimulationCore

extension SandboxScenario {
    /// A streamed run from band 6's gallery (Ember Shafts, lava primary): the
    /// character walks east along the gallery until a lava pocket of the band
    /// comes into the follow camera's view. Seed 2 is the first seed that
    /// shows lava in a 509-cell view within 600 ticks; 160 cells is the
    /// smallest long edge that still shows it, first at tick 23.
    static let streamedLavaBand = SandboxScenario(
        id: "streamed-lava-band",
        title: "Streamed lava band",
        summary: "The character walks east along band 6's gallery (Ember Shafts) in the streamed world until a lava pocket comes into view.",
        durationTicks: 53,
        durationRationale: "Lava first enters the 160-cell camera view at tick 23 of the walk east; 30 more ticks keep the lava on screen.",
        seed: 2,
        start: .gallery(band: 6),
        cameraLongEdgeCells: 160,
        inputs: [
            SandboxInput(tick: 0, action: .move(1)),
        ]
    )
}
