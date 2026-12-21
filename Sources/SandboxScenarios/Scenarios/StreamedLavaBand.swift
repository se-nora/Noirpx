import SimulationCore

extension SandboxScenario {
    /// A streamed run from band 6's gallery (Ember Shafts, lava primary): the
    /// character walks east along the gallery until a lava pocket of the band
    /// comes into the follow camera's view. Seed 3 is the first seed that
    /// shows lava in a 509-cell view within 600 ticks and leaves the character
    /// unhurt (seed 2 shows it from the first tick, but a generated spitling's
    /// shot hurts the character at tick 47); 289 cells is the smallest long
    /// edge that still shows it, first at tick 208.
    static let streamedLavaBand = SandboxScenario(
        id: "streamed-lava-band",
        title: "Streamed lava band",
        summary: "The character walks east along band 6's gallery (Ember Shafts) in the streamed world until a lava pocket comes into view.",
        durationTicks: 238,
        durationRationale: "Lava first enters the 289-cell camera view at tick 208 of the walk east; 30 more ticks keep the lava on screen.",
        seed: 3,
        start: .gallery(band: 6),
        cameraLongEdgeCells: 289,
        inputs: [
            SandboxInput(tick: 0, action: .move(1)),
        ]
    )
}
