import SimulationCore

extension SandboxScenario {
    /// A streamed run from the spawn pad of a world whose terrain has no floor
    /// under the spawn room, with no input: the generator's pad carries the
    /// character. From the middle of that room she would fall 724 cells and die.
    static let streamedStartFloor = SandboxScenario(
        id: "streamed-start-floor",
        title: "Streamed start floor",
        summary: "The character stands on a ledge at the top of the streamed world, over open caverns, and stays there without input.",
        durationTicks: 120,
        durationRationale: "Without the ledge she would leave her start on the first tick; two seconds without input show her standing still.",
        seed: 18_062_509_644_248_692_625,
        start: .spawnPad,
        cameraLongEdgeCells: 160,
        inputs: [],
        showsPlayerHealth: true
    )
}
