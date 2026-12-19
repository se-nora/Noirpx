import SimulationCore

extension SandboxScenario {
    /// A wand holding draw_many, firebolt, ice_shard and waterjet casts once:
    /// the firebolt and the ice shard leave together in one step, the waterjet
    /// follows one step later; the water and the ice settle short of the wall
    /// and the firebolt lights fire where it hits it.
    static let drawManyVolley = SandboxScenario(
        id: "draw-many-volley",
        title: "Draw many fires two spells at once",
        summary: "A draw_many wand fires a firebolt and an ice shard in the same step; the waterjet follows one step later.",
        durationTicks: 79,
        durationRationale: "A 10-tick lead-in (a watchability choice), then the wand casts at tick 10; measured in completed ticks, the firebolt and the ice shard first show together at tick 11 and the waterjet one step later at tick 12; the waterjet is last in flight at tick 19 and the ice shard at tick 21, each leaving a few cells of water or ice, the slow firebolt reaches the wall at tick 46 and lights fire that burns out after tick 78; the box ends on the first tick 79 with nothing in flight and no fire, with no idle tail.",
        worldWidth: 128,
        worldHeight: 64,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 0, y: 0, width: 128, height: 8)),
                SandboxShape(.solid, SandboxRect(x: 44, y: 8, width: 3, height: 40)),
            ],
            player: CellPosition(x: 6, y: 8),
            spells: ["draw_many", "firebolt", "ice_shard", "waterjet"]
        ),
        inputs: [
            SandboxInput(tick: 10, action: .castWand(aim: CellPosition(x: 120, y: 24))),
        ],
        camera: SandboxCamera(center: CellPosition(x: 64, y: 32), longEdgeCells: 128)
    )
}
