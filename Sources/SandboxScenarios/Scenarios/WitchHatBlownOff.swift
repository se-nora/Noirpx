import SimulationCore

extension SandboxScenario {
    /// A blast beside the witch takes her hat off: it flies away from the blast,
    /// lands, slides and lies still while she is stunned. Then she walks over it
    /// and wears it again. Lava sealed in the floor lights the ground.
    static let witchHatBlownOff = SandboxScenario(
        id: "witch-hat-blown-off",
        title: "Blast takes the witch's hat off",
        summary: "A blast beside the witch blows her hat off; it lands, and she walks over it to wear it again.",
        durationTicks: 117,
        durationRationale: "Measured in completed ticks: the hat comes off at 15, lands at 30 and lies still from 36. "
            + "She walks at 91, after her stun, wears it again at 97, stops at 106, and her feet come to rest at 109. "
            + "Eight more ticks (four video frames) show her standing with it.",
        worldWidth: 120,
        worldHeight: 68,
        seed: 1,
        layout: SandboxLayout(
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 118, height: 10)),
                SandboxShape(.lava, SandboxRect(x: 3, y: 7, width: 113, height: 3)),
            ],
            player: CellPosition(x: 30, y: 11)
        ),
        inputs: [
            // Reaches her box, 3 cells to the right, but not the floor.
            SandboxInput(tick: 14, action: .paintedBlast(center: CellPosition(x: 27, y: 16), radius: 4)),
            SandboxInput(tick: 90, action: .move(1)),
            SandboxInput(tick: 105, action: .move(0)),
        ],
        camera: SandboxCamera(center: CellPosition(x: 60, y: 34), longEdgeCells: 120)
    )
}
