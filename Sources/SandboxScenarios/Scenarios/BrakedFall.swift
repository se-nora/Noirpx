import SimulationCore

extension SandboxScenario {
    /// Two drops. The first, off the spawn height onto a ledge, is not braked and
    /// costs health. The second, off the ledge to the floor, is braked by
    /// levitating just above the ground and costs nothing.
    static let brakedFall = SandboxScenario(
        id: "braked-fall",
        title: "Braked fall",
        summary: "A free fall onto a ledge hurts; the next drop is braked by levitating and lands unharmed.",
        durationTicks: 110,
        durationRationale: "The unbraked fall lands at tick 29 (8 HP), the player walks off the ledge at tick 36, levitates on ticks 74-85 and touches down unharmed at tick 83; 27 ticks show the landing.",
        worldWidth: 256,
        worldHeight: 144,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 254, height: 10)),
                SandboxShape(.solid, SandboxRect(x: 96, y: 61, width: 28, height: 4)),
            ],
            player: CellPosition(x: 104, y: 134)
        ),
        inputs: [
            SandboxInput(tick: 36, action: .move(1)),
            SandboxInput(tick: 62, action: .move(0)),
            SandboxInput(tick: 74, action: .levitate(true)),
            SandboxInput(tick: 86, action: .levitate(false)),
        ],
        camera: SandboxCamera(center: CellPosition(x: 128, y: 72), longEdgeCells: 256)
    )
}
