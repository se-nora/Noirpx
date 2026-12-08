import SimulationCore

extension SandboxScenario {
    /// A strip of gunpowder on the floor ignites under a painted line of fire:
    /// the burst of blasts leaves a red-orange flash that fades out over the
    /// 12 ticks after the last blast.
    static let explosionFlash = SandboxScenario(
        id: "explosion-flash",
        title: "Gunpowder blast flash fades out",
        summary: "A gunpowder strip ignites under a line of fire; its red-orange blast flash fades out over 12 ticks.",
        durationTicks: 21,
        durationRationale: "An 8-tick lead-in (a watchability choice: the strip is seen before it burns), then fire at tick 8; measured, the flash is first created at tick 9 and last renewed at tick 9, fades over 12 ticks, and the box ends on the first flash-free tick 21 with no idle tail.",
        worldWidth: 64,
        worldHeight: 40,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 0, y: 0, width: 64, height: 4)),
                SandboxShape(.solid, SandboxRect(x: 0, y: 4, width: 2, height: 8)),
                SandboxShape(.solid, SandboxRect(x: 62, y: 4, width: 2, height: 8)),
                SandboxShape(.gunpowder, SandboxRect(x: 28, y: 4, width: 8, height: 1)),
            ],
            player: CellPosition(x: 4, y: 4)
        ),
        inputs: [
            SandboxInput(tick: 8, action: .paint(.fire, SandboxRect(x: 27, y: 5, width: 10, height: 1))),
        ],
        camera: SandboxCamera(center: CellPosition(x: 32, y: 18), longEdgeCells: 64)
    )
}
