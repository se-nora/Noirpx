import SimulationCore

extension SandboxScenario {
    /// The paint tool's explosion brush at two sizes in one rock mass: a
    /// radius-6 blast leaves a small hole, a radius-40 blast a cavern. A
    /// painted blast damages the player within about its power in cells (320 at
    /// radius 40), so the world is wide and the player stands far out of view.
    static let explosionBrushCraters = SandboxScenario(
        id: "explosion-brush-craters",
        title: "Explosion brush, small and large",
        summary: "The explosion brush blasts one rock mass at radius 6, then at radius 40: a small hole beside a cavern.",
        durationTicks: 105,
        durationRationale: "The blasts apply in ticks 11 and 41; the cavern's loose rock settles by tick 95.",
        worldWidth: 480,
        worldHeight: 128,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 0, y: 0, width: 480, height: 4)),
                // Rows 86 and up stay open air: the in-app playback panel sits there.
                SandboxShape(.solid, SandboxRect(x: 4, y: 4, width: 196, height: 82)),
                // The player's ledge, above the band that completes a level.
                SandboxShape(.solid, SandboxRect(x: 464, y: 4, width: 12, height: 8)),
            ],
            // 342 cells from the large blast: beyond its damage reach.
            player: CellPosition(x: 470, y: 12)
        ),
        inputs: [
            SandboxInput(tick: 10, action: .paintedBlast(center: CellPosition(x: 40, y: 44), radius: 6)),
            SandboxInput(tick: 40, action: .paintedBlast(center: CellPosition(x: 128, y: 44), radius: 40)),
        ],
        camera: SandboxCamera(center: CellPosition(x: 104, y: 60), longEdgeCells: 208)
    )
}
