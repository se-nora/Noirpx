import SimulationCore

extension SandboxScenario {
    /// Two cast bombs from a high perch: one digs a sand bed, one a rock block.
    static let bombCrater = SandboxScenario(
        id: "bomb-crater",
        title: "Bomb craters in sand and rock",
        summary: "From a high pillar the player lobs one bomb into a sand bed and one into a rock block.",
        durationTicks: 62,
        durationRationale: "A 10-tick lead-in (a watchability choice), then the first bomb is cast at tick 10 and explodes in the sand at tick 21; the second is cast at tick 40 and explodes in the rock at tick 50; its flash fades over 12 ticks and the debris is gone by then, so the box ends on the first tick 62 with no projectile, flash or debris, with no idle tail.",
        worldWidth: 96,
        worldHeight: 64,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 0, y: 0, width: 96, height: 8)),
                SandboxShape(.solid, SandboxRect(x: 0, y: 8, width: 46, height: 20)),
                // The pillar keeps the player out of both blasts.
                SandboxShape(.solid, SandboxRect(x: 46, y: 8, width: 5, height: 40)),
                SandboxShape(.sand, SandboxRect(x: 51, y: 8, width: 45, height: 20)),
            ],
            player: CellPosition(x: 48, y: 48),
            spells: ["bomb"]
        ),
        inputs: [
            SandboxInput(tick: 10, action: .cast(spell: "bomb", aim: CellPosition(x: 58, y: 62))),
            SandboxInput(tick: 40, action: .cast(spell: "bomb", aim: CellPosition(x: 38, y: 62))),
        ],
        camera: SandboxCamera(center: CellPosition(x: 48, y: 34), longEdgeCells: 96)
    )
}
