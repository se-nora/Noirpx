import SimulationCore

extension SandboxScenario {
    /// A wand holding timer, firebolt, trigger, golden_touch and bomb casts
    /// once: the firebolt flies carrying a golden touch, which it releases 60
    /// ticks into the flight; the golden touch flies on carrying the bomb and
    /// releases it where it hits the wall, and the bomb explodes there; the
    /// wall is thick enough to survive the blast, so the firebolt ends at it.
    static let nestedPayloadChain = SandboxScenario(
        id: "nested-payload-chain",
        title: "Firebolt chains a golden touch into a bomb",
        summary: "A timer firebolt releases a golden touch mid-air; the golden touch releases a bomb where it hits the wall.",
        durationTicks: 91,
        durationRationale: "A 10-tick lead-in (a watchability choice), then the wand casts at tick 10; measured in completed ticks, the firebolt first shows at tick 12, releases the golden touch at tick 71 (its 60th tick of flight), the golden touch hits the wall and releases the bomb at tick 78, the bomb explodes at tick 79 and its blast flash fades over 12 ticks (last shown at tick 90), and the firebolt hits the wall that survives the blast and is last in flight at tick 88; the box ends on the first tick 91 with no projectile and no flash, with no idle tail.",
        worldWidth: 128,
        worldHeight: 64,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 0, y: 0, width: 128, height: 8)),
                SandboxShape(.sand, SandboxRect(x: 60, y: 8, width: 40, height: 4)),
                SandboxShape(.solid, SandboxRect(x: 82, y: 8, width: 6, height: 40)),
            ],
            player: CellPosition(x: 6, y: 8),
            spells: ["timer", "firebolt", "trigger", "golden_touch", "bomb"]
        ),
        inputs: [
            SandboxInput(tick: 10, action: .castWand(aim: CellPosition(x: 120, y: 30))),
        ],
        camera: SandboxCamera(center: CellPosition(x: 64, y: 32), longEdgeCells: 128)
    )
}
