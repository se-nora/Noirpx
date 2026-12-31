import SimulationCore

extension SandboxScenario {
    /// A streamed run from the band 5 gallery of seed 48: the character stands
    /// still 148 cells from a planned scuttler, outside the scuttler's
    /// territory, and the scuttler patrols: it wanders from tick 120 and walks
    /// 8 cells right toward its first waypoint, where a plain wanderer on the
    /// same ground would turn around and walk left.
    static let streamedTerritoryPatrol = SandboxScenario(
        id: "streamed-territory-patrol",
        title: "Streamed territory patrol",
        summary: "In the band 5 gallery of the streamed world a scuttler far from the standing character walks toward its territory's first waypoint instead of wandering freely.",
        durationTicks: 152,
        durationRationale: "The scuttler idles until it starts wandering at tick 120, 148 cells from the character, and has walked 8 cells toward its waypoint, 93 columns away from 101, at tick 152.",
        seed: 48,
        start: .gallery(band: 5),
        cameraLongEdgeCells: StreamedRun.viewEdgeCells,
        inputs: []
    )
}
