import SimulationCore

extension SandboxScenario {
    /// One painted blast in a rock mass, three ways at once. A crystal wall
    /// (hardness 255) east of the blast absorbs more than the blast's power at
    /// it, so the rock behind it stays whole while the same distance on the
    /// open side is blown out. The blast disk covers a buried gunpowder cell,
    /// which sets off a smaller chained blast later in the same tick. Two
    /// crawlers stand penned on the surface: crawler A only in the painted
    /// blast's reach, crawler B only in the chained blast's reach. A creature
    /// in reach of an event dies from it, so a later event reaches only
    /// creatures earlier ones did not kill: no single creature can show both
    /// events (the weakest blast deals 100 power, more than any creature
    /// survives). Both crawlers dying on the blast tick shows the creatures
    /// applied both explosion events of that tick, not only the last one.
    static let explosionPropagation = SandboxScenario(
        id: "explosion-propagation",
        title: "Explosion propagation",
        summary: "A painted blast leaves the rock behind a crystal wall whole, sets off buried gunpowder in a chained second blast, and kills two crawlers in the same tick, one per blast.",
        durationTicks: 54,
        durationRationale: "A 10-tick lead-in shows both crawlers penned and the gunpowder buried; the painted blast and its chained blast both land in tick 11. Measured, the blast's fires burn out at tick 43 and the last visible change, sand settling, is at tick 44; a 10-tick hold ends the box at 54.",
        worldWidth: 80,
        worldHeight: 64,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 0, y: 0, width: 80, height: 4)),
                // The rock mass; its surface is row 29.
                SandboxShape(.solid, SandboxRect(x: 4, y: 4, width: 70, height: 26)),
                // The shadow wall, flush with the surface, 3 cells east of the blast center.
                SandboxShape(.crystal, SandboxRect(x: 33, y: 20, width: 2, height: 10)),
                // Buried inside the painted blast's disk, 5 cells west of its center.
                SandboxShape(.gunpowder, SandboxRect(x: 25, y: 27, width: 1, height: 1)),
                // Crystal pens on a crystal slab keep each crawler in place
                // until the blast. A crawler with no floor under it, or with
                // blast debris landed in its body, dies before the blast's
                // damage applies, so the floor and posts must outlast both
                // blasts and no surface cell next to a pen may be blown into
                // debris.
                SandboxShape(.crystal, SandboxRect(x: 20, y: 29, width: 13, height: 1)),
                SandboxShape(.crystal, SandboxRect(x: 20, y: 30, width: 1, height: 2)),
                SandboxShape(.crystal, SandboxRect(x: 25, y: 30, width: 1, height: 2)),
                SandboxShape(.crystal, SandboxRect(x: 27, y: 30, width: 1, height: 2)),
                SandboxShape(.crystal, SandboxRect(x: 32, y: 30, width: 1, height: 2)),
                // The player's shelf, beyond both blasts' reach.
                SandboxShape(.solid, SandboxRect(x: 56, y: 30, width: 18, height: 10)),
            ],
            player: CellPosition(x: 62, y: 40),
            creatures: [
                // A: centre (30, 31), 5 cells above the painted blast's centre.
                SandboxCreature(kind: .crawler, position: CellPosition(x: 28, y: 30), direction: -1),
                // B: centre (23, 31), 4 cells above and 2 west of the gunpowder cell.
                SandboxCreature(kind: .crawler, position: CellPosition(x: 21, y: 30), direction: 1),
            ]
        ),
        inputs: [
            SandboxInput(tick: 10, action: .paintedBlast(center: CellPosition(x: 30, y: 26), radius: 6)),
        ],
        camera: SandboxCamera(center: CellPosition(x: 42, y: 35), longEdgeCells: 64),
        showsPlayerHealth: true
    )
}
