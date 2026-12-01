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
    /// for static materials byte-for-byte. Also renders character block and hazard marks
    /// to maintain parity with the monolithic FixturePixels.rasterizeFromRenderFrame.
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
        
        var pixels = [UInt32](repeating: UInt32(0xff1f140f).littleEndian, count: pixelCount)
        var hazardMarks: [(index: Int, parity: Int)] = []
        var renderedChunks = 0
        let visibleChunks = viewport.visibleChunks
        
        // Camera position for projection (rounded to cell)
        let camX = camera.map { Int($0.position.x.rounded()) } ?? viewport.center.x
        let camY = camera.map { Int($0.position.y.rounded()) } ?? viewport.center.y
        
        // Character position (lower-left) derived from camera target center
        let charWidth = FixtureCharacter.width
        let charHeight = FixtureCharacter.height
        let cameraTarget = CellPosition(
            x: Int(frame.camera.targetCenter.x.rounded()),
            y: Int(frame.camera.targetCenter.y.rounded())
        )
        let charX = cameraTarget.x - charWidth / 2
        let charY = cameraTarget.y - charHeight / 2
        
        // Render material from visible chunks using snapshot data
        for chunk in snapshot.chunks.fullChunks where visibleChunks.contains(chunk.position) {
            var chunkVisible = false
            for (index, material) in chunk.cells.enumerated() where material != .empty {
                let worldX = chunk.position.x * Simulation.chunkWidth + index % Simulation.chunkWidth
                let worldY = chunk.position.y * Simulation.chunkWidth + index / Simulation.chunkWidth
                let x = worldX - camX + width / 2
                let y = height / 2 - 1 - worldY + camY
                guard (0..<width).contains(x), (0..<height).contains(y) else { continue }
                chunkVisible = true
                
                // Only pitch/oil consult the thermal state for color; skip the read otherwise.
                let isPitchOrOil = material == .pitch || material == .oil
                let isBurning = isPitchOrOil ? chunk.thermalStates[index].isBurning : false
                
                // Use atlas sampling with shimmer and animation
                let color = atlas.sampleMaterial(
                    material: material,
                    worldX: worldX,
                    worldY: worldY,
                    tick: frame.tick,
                    isBurning: isBurning
                )
                
                // For pitch/oil burning, the atlas only contains cold palette.
                // Override with burning palette colors directly (matches FixturePixels).
                let finalColor: UInt32
                if isBurning && isPitchOrOil {
                    let baseIdx = Int(FixturePixels.paletteHash(worldX, worldY, material) & 3)
                    let shimmerOffset = MaterialAtlas.shimmerOffset(
                        for: material, tick: frame.tick, isBurning: true
                    )
                    let paletteIdx = (baseIdx + shimmerOffset) & 3
                    finalColor = material == .pitch
                        ? FixturePixels.pitchBurningPalette[paletteIdx]
                        : FixturePixels.oilBurningPalette[paletteIdx]
                } else {
                    finalColor = color
                }
                
                pixels[y * width + x] = finalColor.littleEndian
                
                // Hazard marks (fire/lava/acid/burning pitch/oil) - character-based logic
                let inside = (worldX >= charX && worldX < charX + charWidth &&
                              worldY >= charY && worldY < charY + charHeight)
                let pitchEdge = material == .pitch
                    && ((worldX >= charX && worldX < charX + charWidth
                         && (worldY == charY - 1 || worldY == charY + charHeight))
                        || (worldY >= charY && worldY < charY + charHeight
                            && (worldX == charX - 1 || worldX == charX + charWidth)))
                if (inside && material == .fire)
                    || ((inside || pitchEdge) && (material == .oil || material == .pitch)
                        && chunk.thermalStates[index].isBurning) {
                    hazardMarks.append((y * width + x, (worldX ^ worldY) & 1))
                }
            }
            if chunkVisible { renderedChunks += 1 }
        }
        
        // Draw character block (player)
        for dy in 0..<charHeight {
            for dx in 0..<charWidth {
                let x = charX + dx - camX + width / 2
                let y = height / 2 - 1 - charY - dy + camY
                guard (0..<width).contains(x), (0..<height).contains(y) else { continue }
                let color: UInt32 = 0xffe6e2b4
                pixels[y * width + x] = color.littleEndian
            }
        }
        
        // Hazard contrast (fire/lava/acid/burning pitch-oil boundaries against character)
        let marked = Set(hazardMarks.map(\.index))
        for mark in hazardMarks {
            let x = mark.index % width
            let y = mark.index / width
            var neighbors: [Int] = []
            if x > 0 { neighbors.append(mark.index - 1) }
            if x + 1 < width { neighbors.append(mark.index + 1) }
            if y > 0 { neighbors.append(mark.index - width) }
            if y + 1 < height { neighbors.append(mark.index + width) }
            let color: UInt32
            let visible = neighbors.filter { !marked.contains($0) }
            if !visible.isEmpty {
                let values = visible.map { luminance(UInt32(littleEndian: pixels[$0])) }
                let black = values.map { ($0 + 0.05) / 0.05 }.min() ?? 1
                let white = values.map { 1.05 / ($0 + 0.05) }.min() ?? 1
                color = white >= black ? 0xffffffff : 0xff000000
            } else {
                color = mark.parity == 0 ? 0xff000000 : 0xffffffff
            }
            pixels[mark.index] = color.littleEndian
        }
        
        // Convert to [UInt8] (RGBA little-endian)
        return pixels.withUnsafeBytes { Array($0) }
    }
}

// MARK: - Helpers (copied from FixturePixels for parity)

private func luminance(_ base: UInt32) -> Double {
    func linear(_ component: UInt32) -> Double {
        let value = Double(component) / 255
        return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear(base & 0xff)
        + 0.7152 * linear((base >> 8) & 0xff)
        + 0.0722 * linear((base >> 16) & 0xff)
}