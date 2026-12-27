import SimulationCore

extension SandboxScenario {
    static let materialTerrainTiers = SandboxScenario(
        id: "material-terrain-tiers",
        title: "Material Terrain Tiers",
        summary: "Shows all 9 new terrain materials with melt/burn interactions",
        durationTicks: 2000,
        durationRationale: "Permafrost melt (neighbor heat check), coal/wood ignition and burnout (80/100 ticks), and tier stability all complete within ~1500 ticks; 2000 provides margin without idle tail.",
        worldWidth: 160,
        worldHeight: 200,
        seed: 0xCAFEBABE,
        layout: SandboxLayout(
            shapes: [
                // Vertical column showing all 9 tiers from top to bottom
                // Each tier 10 cells tall, spaced by 2 cells of air
                // Build using SandboxShape(material, SandboxRect(x:y:width:height:))
                SandboxShape(.topsoil,    SandboxRect(x: 75, y: 20,  width: 10, height: 10)),
                SandboxShape(.sandstone,  SandboxRect(x: 75, y: 32,  width: 10, height: 10)),
                SandboxShape(.permafrost, SandboxRect(x: 75, y: 44,  width: 10, height: 10)),
                SandboxShape(.coal,       SandboxRect(x: 75, y: 56,  width: 10, height: 10)),
                SandboxShape(.wood,       SandboxRect(x: 75, y: 68,  width: 10, height: 10)),
                SandboxShape(.volcanicRock, SandboxRect(x: 75, y: 80, width: 10, height: 10)),
                SandboxShape(.denseRock,  SandboxRect(x: 75, y: 92,  width: 10, height: 10)),
                SandboxShape(.metal,      SandboxRect(x: 75, y: 104, width: 10, height: 10)),
                SandboxShape(.glass,      SandboxRect(x: 75, y: 116, width: 10, height: 10)),
                // Heat sources ADJACENT to permafrost/coal/wood to ensure melt/burn within time box
                SandboxShape(.fire, SandboxRect(x: 85, y: 44, width: 1, height: 10)),  // adjacent to permafrost (x=75+10=85)
                SandboxShape(.fire, SandboxRect(x: 85, y: 56, width: 1, height: 10)),  // adjacent to coal
                SandboxShape(.fire, SandboxRect(x: 85, y: 68, width: 1, height: 10)),  // adjacent to wood
            ],
            player: CellPosition(x: 80, y: 100)
        ),
        inputs: [],
        camera: SandboxCamera(center: CellPosition(x: 80, y: 100), longEdgeCells: 100),
        showsPlayerHealth: false,
        sourceFile: #fileID
    )
}