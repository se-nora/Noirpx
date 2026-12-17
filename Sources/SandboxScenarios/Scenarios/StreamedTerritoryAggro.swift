import SimulationCore

extension SandboxScenario {
    /// A streamed run from the band 5 gallery: the character stands still
    /// inside the territory of a planned scuttler that is farther away than it
    /// can detect, and the scuttler chases it from tick 1, closing 20 cells by
    /// tick 80.
    static let streamedTerritoryAggro = SandboxScenario(
        id: "streamed-territory-aggro",
        title: "Streamed territory aggro",
        summary: "In the band 5 gallery of the streamed world a scuttler beyond its detection radius runs at the standing character, because the character is inside the scuttler's territory.",
        durationTicks: 80,
        durationRationale: "The scuttler starts chasing at tick 1 from 57 cells away, beyond its detection radius of 35, and has closed the gap to 37 cells at tick 80.",
        seed: 337,
        start: .gallery(band: 5),
        cameraLongEdgeCells: 200,
        inputs: []
    )
}
