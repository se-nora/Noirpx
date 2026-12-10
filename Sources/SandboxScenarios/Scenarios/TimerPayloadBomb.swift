import SimulationCore

extension SandboxScenario {
    /// A wand holding timer, firebolt and bomb casts once: the firebolt flies
    /// carrying the bomb, which it releases 60 ticks into the flight; the bomb
    /// falls into a sand bed and explodes, and the firebolt ends at a wall just
    /// beyond the release point.
    static let timerPayloadBomb = SandboxScenario(
        id: "timer-payload-bomb",
        title: "Timer bolt releases a bomb mid-flight",
        summary: "A timer-modified firebolt carries a bomb and releases it 60 ticks into the flight; the bomb blasts the sand bed below.",
        durationTicks: 89,
        durationRationale: "A 10-tick lead-in (a watchability choice), then the wand casts at tick 10; measured in completed ticks, the firebolt first shows at tick 12, the bomb is released at tick 71 (the firebolt's 60th tick of flight) and explodes at tick 77, the firebolt hits the wall at tick 85, and the blast flash fades over 12 ticks; the box ends on the first tick 89 with no projectile and no flash, with no idle tail.",
        worldWidth: 128,
        worldHeight: 64,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 0, y: 0, width: 128, height: 8)),
                SandboxShape(.sand, SandboxRect(x: 60, y: 8, width: 40, height: 4)),
                SandboxShape(.solid, SandboxRect(x: 82, y: 8, width: 3, height: 40)),
            ],
            player: CellPosition(x: 6, y: 8),
            spells: ["timer", "firebolt", "bomb"]
        ),
        inputs: [
            SandboxInput(tick: 10, action: .castWand(aim: CellPosition(x: 120, y: 30))),
        ],
        camera: SandboxCamera(center: CellPosition(x: 64, y: 32), longEdgeCells: 128)
    )
}
