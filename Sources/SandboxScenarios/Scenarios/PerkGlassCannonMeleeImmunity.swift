import SimulationCore

extension SandboxScenario {
    /// A crawler walks into the player and bites without effect (melee
    /// immunity), then one ice shard kills it: glass cannon doubles both of
    /// the shard's hits.
    static let perkGlassCannonMeleeImmunity = SandboxScenario(
        id: "perk-glass-cannon-melee-immunity",
        title: "Glass cannon and melee immunity",
        summary: "A crawler's bite takes no health, then one ice shard kills it at doubled damage.",
        durationTicks: 108,
        durationRationale: "The crawler's first bite lands at tick 66, the shard is cast at tick 86 and kills at tick 88; 20 ticks show the aftermath.",
        worldWidth: 128,
        worldHeight: 72,
        seed: 1,
        layout: SandboxLayout(
            shapes: [SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 126, height: 10))],
            player: CellPosition(x: 80, y: 11),
            creatures: [SandboxCreature(kind: .crawler, position: CellPosition(x: 66, y: 11), direction: 1)],
            spells: ["ice_shard"],
            perks: [.glassCannon, .meleeImmunity]
        ),
        inputs: [SandboxInput(tick: 86, action: .castWand(aim: CellPosition(x: 76, y: 12)))],
        camera: SandboxCamera(center: CellPosition(x: 64, y: 20), longEdgeCells: 128),
        showsPlayerHealth: true
    )
}
