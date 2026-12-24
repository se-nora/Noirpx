import SimulationCore

extension SandboxScenario {
    /// One cast of the whole wand throws two timer carriers at the same aim: the
    /// first releases a plain bomb, the second has two speed_up between it and
    /// its bomb, so the released bomb flies faster and craters the sand
    /// farther along. The two releases come from the same place two ticks apart.
    static let payloadSpeedUp = SandboxScenario(
        id: "payload-speed-up",
        title: "Speed up throws the payload farther",
        summary: "Two timer bolts release a bomb each mid-flight; speed_up before the second bomb throws it past the first one's crater.",
        durationTicks: 92,
        durationRationale: "A 10-tick lead-in (a watchability choice), then the wand casts at tick 10; measured in completed ticks, the two carriers release their bombs at ticks 71 and 73, the plain bomb hits the sand at tick 77 and the faster one at tick 80, and the second 12-tick flash last shows on tick 91; the box ends on the first tick 92 with no projectile and no flash, with no idle tail.",
        worldWidth: 128,
        worldHeight: 64,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 0, y: 0, width: 128, height: 8)),
                SandboxShape(.sand, SandboxRect(x: 60, y: 8, width: 50, height: 4)),
                SandboxShape(.solid, SandboxRect(x: 82, y: 22, width: 3, height: 26)),
            ],
            player: CellPosition(x: 6, y: 8),
            spells: ["timer", "firebolt", "bomb", "timer", "firebolt", "speed_up", "speed_up", "bomb"]
        ),
        inputs: [
            SandboxInput(tick: 10, action: .castWand(aim: CellPosition(x: 120, y: 30))),
        ],
        camera: SandboxCamera(center: CellPosition(x: 64, y: 32), longEdgeCells: 128)
    )
}
