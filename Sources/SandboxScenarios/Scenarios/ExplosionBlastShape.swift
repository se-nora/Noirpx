import SimulationCore

extension SandboxScenario {
    /// A round pocket of gunpowder blows inside a thick rock mass, against an
    /// indestructible wall. The chained blasts open a rounded crater and leave
    /// crumbled rock as sand in it, while the rock behind the wall stays whole.
    static let explosionBlastShape = SandboxScenario(
        id: "explosion-blast-shape",
        title: "Round blasts, crumbled rock, wall shadow",
        summary: "A gunpowder pocket blows a rounded, sand-floored crater into rock; the rock behind the wall stays whole.",
        durationTicks: 22,
        durationRationale: "An 8-tick lead-in (a watchability choice: the rock and its pocket are seen whole), then fire in the middle of the pocket at tick 8; measured, the blast flashes are created at ticks 9 and 10, the second fades over 12 ticks, and the box ends on the first flash-free tick 22 with no idle tail.",
        worldWidth: 64,
        worldHeight: 40,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 0, y: 0, width: 64, height: 4)),
                SandboxShape(.solid, SandboxRect(x: 0, y: 4, width: 2, height: 8)),
                SandboxShape(.solid, SandboxRect(x: 62, y: 4, width: 2, height: 8)),
                SandboxShape(.solid, SandboxRect(x: 20, y: 4, width: 25, height: 12)),
                SandboxShape(.sanctuaryWall, SandboxRect(x: 33, y: 0, width: 1, height: 24)),
                SandboxShape(.gunpowder, SandboxRect(x: 29, y: 9, width: 3, height: 1)),
                SandboxShape(.gunpowder, SandboxRect(x: 28, y: 10, width: 5, height: 3)),
                SandboxShape(.gunpowder, SandboxRect(x: 29, y: 13, width: 3, height: 1)),
            ],
            player: CellPosition(x: 4, y: 4)
        ),
        inputs: [
            SandboxInput(tick: 8, action: .paint(.fire, SandboxRect(x: 30, y: 11, width: 1, height: 1))),
        ],
        camera: SandboxCamera(center: CellPosition(x: 31, y: 13), longEdgeCells: 22)
    )
}
