import SimulationCore

extension SandboxScenario {
    /// A streamed run through the sanctuary at the first band boundary: the
    /// character falls down the guide corridor into the room's hall, rests,
    /// walks to the hole in the hall floor, drops into the undercroft, walks
    /// back to the opening in its floor and falls on into the next band. The
    /// seed's room is centered on x 8,798 and crosses at depth 4,344; only
    /// `move` inputs drive the character.
    static let streamedSanctuaryCrossing = SandboxScenario(
        id: "streamed-sanctuary-crossing",
        title: "Streamed sanctuary crossing",
        summary: "The character lands unhurt in the sanctuary at the first band boundary, rests, and walks out through the undercroft into the next band.",
        durationTicks: 300,
        durationRationale: "The character is inside the room at tick 49 and lands on the hall floor at full health at tick 60, rests until the walk starts at tick 130, lands in the undercroft at tick 183 and leaves the room through its floor at tick 258; 42 more ticks show the fall continuing into the next band.",
        seed: 0x5717_EA3D_0000_0011,
        start: .corridor(depth: 4_190),
        cameraLongEdgeCells: 160,
        inputs: [
            SandboxInput(tick: 130, action: .move(1)),
            SandboxInput(tick: 190, action: .move(-1)),
        ],
        showsPlayerHealth: true
    )
}
