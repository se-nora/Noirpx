import SimulationCore

extension SandboxScenario {
    /// A streamed run from the spawn pad: the character walks off the pad into
    /// the guide corridor's opening in the spawn-room floor and falls down the
    /// shaft past depth 600, the camera following it while chunks stream in
    /// below and the HUD's `Depth <n>` readout counts the fall. Seed 351's
    /// corridor runs straight over depths 59...719, so once the body is within
    /// 4 cells of the corridor's center column (tick 11) no more steering is
    /// needed.
    static let guideCorridorDescent = SandboxScenario(
        id: "guide-corridor-descent",
        title: "Guide corridor descent",
        summary: "The character walks off the spawn pad into the guide corridor and falls down the shaft past depth 600, the HUD's Depth readout rising with it, while the streamed world loads chunks below it.",
        durationTicks: 216,
        durationRationale: "The character walks off the pad into the shaft by tick 11 and first reaches depth 600 at tick 186, after 102 chunk installs since the start; 30 more ticks show the fall continuing below that depth.",
        seed: 351,
        start: .spawnPad,
        cameraLongEdgeCells: 160,
        inputs: [
            SandboxInput(tick: 0, action: .move(1)),
            SandboxInput(tick: 11, action: .move(0)),
        ]
    )
}
