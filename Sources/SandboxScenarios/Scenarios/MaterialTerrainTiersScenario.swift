import SimulationCore

extension SandboxScenario {
    static let materialTerrainTiers = SandboxScenario(
        id: "material-terrain-tiers",
        title: "Material Terrain Tiers",
        summary: "Shows all 9 new terrain materials with melt, burn and acid interactions",
        durationTicks: 136,
        durationRationale: "Acid eats half of the topsoil, sandstone and volcanic rock troughs by ticks 6, 12 and 35; wood burns out at 112 and the dense rock trough is half gone at 128.",
        worldWidth: 160,
        worldHeight: 200,
        seed: 0xCAFEBABE,
        layout: SandboxLayout(
            // A row of all nine tiers on a floor above the exit band, 10x10 each
            // with a 2-cell gap; one-cell fire columns touch permafrost, coal
            // and wood. Above the row, one acid trough for each of four tiers,
            // softest on the left.
            shapes: [
                SandboxShape(.solid, SandboxRect(x: 1, y: 19, width: 158, height: 1)),
                SandboxShape(.permafrost, SandboxRect(x: 27, y: 20, width: 10, height: 10)),
                SandboxShape(.sandstone, SandboxRect(x: 39, y: 20, width: 10, height: 10)),
                SandboxShape(.topsoil, SandboxRect(x: 51, y: 20, width: 10, height: 10)),
                SandboxShape(.denseRock, SandboxRect(x: 63, y: 20, width: 10, height: 10)),
                SandboxShape(.volcanicRock, SandboxRect(x: 75, y: 20, width: 10, height: 10)),
                SandboxShape(.metal, SandboxRect(x: 87, y: 20, width: 10, height: 10)),
                SandboxShape(.glass, SandboxRect(x: 99, y: 20, width: 10, height: 10)),
                SandboxShape(.coal, SandboxRect(x: 111, y: 20, width: 10, height: 10)),
                SandboxShape(.wood, SandboxRect(x: 123, y: 20, width: 10, height: 10)),
                SandboxShape(.fire, SandboxRect(x: 37, y: 20, width: 1, height: 10)),
                SandboxShape(.fire, SandboxRect(x: 110, y: 20, width: 1, height: 10)),
                SandboxShape(.fire, SandboxRect(x: 133, y: 20, width: 1, height: 10)),
            ]
                + materialAcidTrough(.topsoil, x: 44)
                + materialAcidTrough(.sandstone, x: 60)
                + materialAcidTrough(.volcanicRock, x: 76)
                + materialAcidTrough(.denseRock, x: 92),
            player: CellPosition(x: 17, y: 20)
        ),
        inputs: [],
        camera: SandboxCamera(center: CellPosition(x: 76, y: 40), longEdgeCells: 128),
        showsPlayerHealth: false,
        sourceFile: #fileID
    )

    /// A metal trough from `x`, 10 cells wide inside, holding four rows of
    /// `material` under four rows of acid.
    private static func materialAcidTrough(_ material: Material, x: Int) -> [SandboxShape] {
        [
            SandboxShape(.metal, SandboxRect(x: x, y: 40, width: 12, height: 1)),
            SandboxShape(.metal, SandboxRect(x: x, y: 41, width: 1, height: 10)),
            SandboxShape(.metal, SandboxRect(x: x + 11, y: 41, width: 1, height: 10)),
            SandboxShape(material, SandboxRect(x: x + 1, y: 41, width: 10, height: 4)),
            SandboxShape(.acid, SandboxRect(x: x + 1, y: 45, width: 10, height: 4)),
        ]
    }
}
