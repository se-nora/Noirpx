import SimulationCore

extension SandboxScenario {
    /// The witch stands, runs along a passage lit by two lava veins sealed in
    /// its rock, climbs a one-cell step without a jump, runs on into a hall
    /// without any glowing cell, climbs a three-cell step, the highest she walks
    /// up, jumps, lands, and stops. Nothing but her moves.
    static let witchWalkStepJump = SandboxScenario(
        id: "witch-walk-step-jump",
        title: "Witch walks, steps up and jumps",
        summary: "The witch runs past glowing lava veins and climbs a one-cell step, then climbs a three-cell step and jumps in a dark hall.",
        durationTicks: 122,
        durationRationale: "Measured in completed ticks: she starts at 9, climbs the one-cell step at 38, enters the dark hall at 62, "
            + "climbs the three-cell step at 68, jumps at 79, peaks at 89, lands at 103, stops at 111, "
            + "and her feet come to rest at 114. "
            + "Eight more ticks (four video frames) show her standing.",
        worldWidth: 120,
        worldHeight: 68,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                // Floor, one cell higher from x 42 on and three more from x 72 on.
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 118, height: 10)),
                SandboxShape(.solid, SandboxRect(x: 42, y: 11, width: 77, height: 1)),
                SandboxShape(.solid, SandboxRect(x: 72, y: 12, width: 47, height: 3)),
                // Low passage ceiling over the first half, high hall ceiling after
                // it. Both end below the rows the playback panel covers.
                SandboxShape(.solid, SandboxRect(x: 1, y: 33, width: 56, height: 25)),
                SandboxShape(.solid, SandboxRect(x: 57, y: 52, width: 62, height: 6)),
                // Lava veins, one rock cell behind the ceiling and the lower floor.
                SandboxShape(.lava, SandboxRect(x: 3, y: 34, width: 46, height: 3)),
                SandboxShape(.lava, SandboxRect(x: 3, y: 7, width: 46, height: 3)),
            ],
            player: CellPosition(x: 6, y: 11)
        ),
        inputs: [
            SandboxInput(tick: 8, action: .move(1)),
            SandboxInput(tick: 78, action: .jump),
            SandboxInput(tick: 110, action: .move(0)),
        ],
        camera: SandboxCamera(center: CellPosition(x: 60, y: 34), longEdgeCells: 120)
    )
}
