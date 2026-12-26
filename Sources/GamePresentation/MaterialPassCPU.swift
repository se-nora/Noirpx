import Foundation
import SimulationCore

/// CPU fallback for MaterialPass. Produces identical output to the GPU path
/// for headless / deterministic testing. No Metal dependency.
public struct MaterialPassCPU: Sendable {
    private let atlas: MaterialAtlas
    
    public init(atlas: MaterialAtlas = MaterialAtlas()) {
        self.atlas = atlas
    }
    
    /// Executes material rendering on CPU, matching FixturePixels rasterization
    /// for static materials byte-for-byte. Also renders the player's hazard marks
    /// to maintain parity with the monolithic FixturePixels.rasterizeFromRenderFrame.
    /// The witch is not a cell layer; `RenderGraph.image` draws her.
    /// - Parameters:
    ///   - viewport: FixtureViewport for world→pixel projection
    ///   - frame: RenderFrame (tick, cameraTarget, projectiles, debris, creatures)
    ///   - camera: Camera position for projection (nil → viewport center)
    ///   - snapshot: Simulation snapshot (nil → clear buffer)
    /// - Returns: RGBA byte array (viewport.columns × viewport.rows × 4)
    public func execute(
        viewport: FixtureViewport,
        frame: RenderFrame,
        camera: RenderCamera? = nil,
        snapshot: SimulationSnapshot?
    ) -> [UInt8] {
        let width = viewport.columns
        let height = viewport.rows
        let pixelCount = width * height
        
        guard let snapshot = snapshot else {
            return [UInt8](repeating: 0, count: pixelCount * 4)
        }
        
        let visibleChunks = viewport.visibleChunks

        // Camera position for projection (rounded to cell)
        let camX = camera.map { Int($0.position.x.rounded()) } ?? viewport.center.x
        let camY = camera.map { Int($0.position.y.rounded()) } ?? viewport.center.y

        // Background behind empty cells, world-locked with the same projection
        // as the materials below: pixel (col, row) shows (camX - width/2 + col, camY + height/2 - 1 - row).
        var pixels = FixturePixels.backgroundPixels(width: width, height: height, originX: camX - width / 2,
                                                    topY: camY + height / 2 - 1, source: frame.background)

        // Render material from visible chunks using snapshot data
        for chunk in snapshot.fullChunks where visibleChunks.contains(chunk.position) {
            for (index, material) in chunk.cells.enumerated() where material != .empty {
                let worldX = chunk.position.x * Simulation.chunkWidth + index % Simulation.chunkWidth
                let worldY = chunk.position.y * Simulation.chunkWidth + index / Simulation.chunkWidth
                let x = worldX - camX + width / 2
                let y = height / 2 - 1 - worldY + camY
                guard (0..<width).contains(x), (0..<height).contains(y) else { continue }
                // Only pitch/oil consult the thermal state for color; skip the read otherwise.
                let isPitchOrOil = material == .pitch || material == .oil
                let isBurning = isPitchOrOil ? chunk.thermalStates[index].isBurning : false
                
                // Use shared cellColor function for byte-for-byte parity with FixturePixels
                let color = FixturePixels.cellColor(
                    material: material,
                    isBurning: isBurning,
                    worldX: worldX,
                    worldY: worldY,
                    tick: frame.tick
                )
                
                pixels[y * width + x] = color.littleEndian
            }
        }
        
        let marks = PlayerOverlay.hazardMarks(in: snapshot, player: frame.playerPosition, cameraX: camX, cameraY: camY,
                                              columns: width, rows: height)
        PlayerOverlay.drawMarks(marks, player: frame.playerPosition, cameraX: camX, cameraY: camY,
                                into: &pixels, width: width, height: height)
        
        // Convert to [UInt8] (RGBA little-endian)
        return pixels.withUnsafeBytes { Array($0) }
    }
}
