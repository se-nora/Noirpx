import SimulationCore

extension SandboxScenario {
    /// A free fall off the spawn height onto a ledge is not braked and costs
    /// health. The player then jumps off the ledge's side while levitating high
    /// at full speed, drops, brakes just above the floor and lands unharmed.
    static let brakedFall = SandboxScenario(
        id: "braked-fall",
        title: "Levitation climb and braked fall",
        summary: "A free fall hurts; a fast levitating climb and a drop braked near the floor do not.",
        durationTicks: 160,
        durationRationale: "Measured in completed ticks: the unbraked fall lands at tick 29, the jump into the levitating climb starts on 37 and reaches full speed on 43, the first tick without thrust is 87, the drop reaches terminal speed on 104, the brake holds from 140 through 143 and the floor landing is on 148, leaving 12 ticks to settle.",
        worldWidth: 256,
        worldHeight: 160,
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
            SandboxInput(tick: 36, action: .jump),
            SandboxInput(tick: 36, action: .levitate(true)),
            SandboxInput(tick: 62, action: .move(0)),
            SandboxInput(tick: 86, action: .levitate(false)),
            SandboxInput(tick: 139, action: .levitate(true)),
            SandboxInput(tick: 143, action: .levitate(false)),
        ],
        camera: SandboxCamera(center: CellPosition(x: 128, y: 80), longEdgeCells: 288)
    )
}
