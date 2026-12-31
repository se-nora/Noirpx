import SimulationCore

extension SandboxScenario {
    /// A generated cave, not an authored one: the character leaves the spawn pad,
    /// falls down the shaft and walks away through the caverns below.
    static let generatedShaftDescent = SandboxScenario(
        id: "generated-shaft-descent",
        title: "Down a generated shaft",
        summary: "The player drops from the spawn pad through the shaft and walks out through a tunnel a larger body also fits.",
        durationTicks: 178,
        durationRationale: "The body enters the shaft at tick 10, is in a carved tunnel from tick 136 and has walked out of it at tick 148; 30 more ticks show it carrying on through the cavern.",
        worldWidth: generatedShaftWorld.size.width,
        // The rows above the cave stay open air: the in-app playback panel sits there.
        worldHeight: generatedShaftWorld.size.height + 18,
        seed: generatedShaftWorld.seed,
        layout: SandboxLayout(shapes: scenarioShapes(of: generatedShaftWorld),
                              player: scenarioCell(generatedShaftWorld.spawn, in: generatedShaftWorld)),
        inputs: [
            SandboxInput(tick: 0, action: .move(-1)),
            SandboxInput(tick: 20, action: .move(0)),
            SandboxInput(tick: 110, action: .move(1)),
        ] + SandboxInput.repeating(.jump, from: 120, through: 160, every: 20),
        camera: SandboxCamera(center: CellPosition(x: 96, y: 92), longEdgeCells: 192)
    )

    static let generatedShaftWorld = CaveWorldGenerator(seed: 12, width: 256, height: 128).generate()

    /// `cell` of `world` in scenario coordinates, whose origin is the world's corner.
    static func scenarioCell(_ cell: CellPosition, in world: CaveWorld) -> CellPosition {
        CellPosition(x: cell.x + world.size.width / 2, y: cell.y + world.size.height / 2)
    }

    /// `world` as horizontal runs of one material, bottom row first.
    static func scenarioShapes(of world: CaveWorld) -> [SandboxShape] {
        let size = world.size
        var shapes: [SandboxShape] = []
        for row in 0..<size.height {
            func material(_ column: Int) -> Material {
                world.material(at: CellPosition(x: column - size.width / 2, y: row - size.height / 2))
            }
            var start = 0
            while start < size.width {
                var end = start + 1
                while end < size.width, material(end) == material(start) { end += 1 }
                if material(start) != .empty {
                    shapes.append(SandboxShape(material(start), SandboxRect(x: start, y: row, width: end - start, height: 1)))
                }
                start = end
            }
        }
        return shapes
    }
}
