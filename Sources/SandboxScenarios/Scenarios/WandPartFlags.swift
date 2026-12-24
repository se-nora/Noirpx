import SimulationCore

extension SandboxScenario {
    /// A wand assembled from flagged parts: its mana ceiling is below the cost
    /// of every spell and its cone is wide, yet each step casts two spells and
    /// an always-cast firebolt straight down the aim line.
    static let wandPartFlags = SandboxScenario(
        id: "wand-part-flags",
        title: "Wand part flags: free, straight, chained",
        summary: "A wand with almost no mana and a wide spread casts a water jet and an ice shard in one step, with an always-cast firebolt, straight along the aim line, twice.",
        durationTicks: 100,
        durationRationale: "A 10-tick lead-in (a watchability choice), then the wand casts at tick 10; measured in completed ticks, the first group is in flight from tick 11 and the second, one 20-tick cast delay later, from tick 32; the second group's firebolts hit the wall last, in flight until tick 67, and the fire is last alight at tick 99; the box ends on the first tick 100 with nothing in flight and no fire, with no idle tail.",
        worldWidth: 128,
        worldHeight: 64,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 0, y: 0, width: 128, height: 8)),
                SandboxShape(.solid, SandboxRect(x: 44, y: 8, width: 3, height: 40)),
            ],
            player: CellPosition(x: 6, y: 8),
            spells: ["waterjet", "ice_shard", "waterjet", "ice_shard"],
            wandParts: [
                // Four slots, and at most 4 of the 30 base mana: every spell costs more.
                WandPart(partType: .core, tier: 0,
                         statDeltas: WandStatDeltas(capacityDelta: 3, manaMaxDelta: -29),
                         flags: [.manaFree], partId: "showcase-core"),
                // Keeps the base cast delay of 20 ticks between the two groups.
                WandPart(partType: .grip, tier: 0, statDeltas: WandStatDeltas(),
                         flags: [.chainCast], partId: "showcase-grip"),
                // A cone of about 40 degrees, which noSpread ignores.
                WandPart(partType: .emitter, tier: 0, statDeltas: WandStatDeltas(spreadDelta: 30),
                         flags: [.noSpread, .alwaysCast], partId: "showcase-emitter"),
            ]
        ),
        inputs: [
            SandboxInput(tick: 10, action: .castWand(aim: CellPosition(x: 120, y: 24))),
        ],
        camera: SandboxCamera(center: CellPosition(x: 64, y: 32), longEdgeCells: 128)
    )
}
