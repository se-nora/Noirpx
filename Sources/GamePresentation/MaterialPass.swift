import Foundation
import SimulationCore

/// Renders materials from snapshot chunks, plus the character block and hazard marks.
/// Matches FixturePixels.rasterizeFromRenderFrame material + character + hazard logic exactly.
public struct MaterialPass: RenderPass {
    public init() {}

    public func execute(context: RenderContext, frame: RenderFrame) -> LayerOutput {
        guard let snapshot = context.snapshot else {
            let pixelCount = context.viewport.columns * context.viewport.rows
            return LayerOutput(pixels: [UInt8](repeating: 0, count: pixelCount * 4), renderedChunks: 0, drawCalls: 0)
        }

        let width = context.viewport.columns
        let height = context.viewport.rows
        let pixelCount = width * height

        func luminance(_ base: UInt32) -> Double {
            func linear(_ component: UInt32) -> Double {
                let value = Double(component) / 255
                return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(base & 0xff)
                + 0.7152 * linear((base >> 8) & 0xff)
                + 0.0722 * linear((base >> 16) & 0xff)
        }

        var pixels = [UInt32](repeating: UInt32(0xff1f140f).littleEndian, count: pixelCount)
        var hazardMarks: [(index: Int, parity: Int)] = []
        var renderedChunks = 0
        let visibleChunks = context.viewport.visibleChunks

        let shimmerPeriod: UInt64 = 8
        let shimmerHalf = shimmerPeriod / 2

        // Camera position for projection (rounded to cell)
        let camX = context.camera.map { Int($0.position.x.rounded()) } ?? context.viewport.center.x
        let camY = context.camera.map { Int($0.position.y.rounded()) } ?? context.viewport.center.y

        // Render material from visible chunks using snapshot data
        for chunk in snapshot.chunks where visibleChunks.contains(chunk.position) {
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
                let baseIdx = Int(FixturePixels.paletteHash(worldX, worldY, material) & 3)
                let shimmers = FixturePixels.isShimmerMaterial[Int(material.rawValue)]
                    || (isBurning && isPitchOrOil)
                let shimmerOffset: Int = shimmers && frame.tick % shimmerPeriod < shimmerHalf ? 1 : 0

                // For pitch/oil burning, use burning palette; shimmer also applies to burning pitch/oil.
                let paletteIdx = (baseIdx + shimmerOffset) & 3
                let color: UInt32
                switch material {
                case .empty:
                    continue
                case .pitch:
                    color = isBurning ? FixturePixels.pitchBurningPalette[paletteIdx] : FixturePixels.pitchColdPalette[paletteIdx]
                case .oil:
                    color = isBurning ? FixturePixels.oilBurningPalette[paletteIdx] : FixturePixels.oilColdPalette[paletteIdx]
                default:
                    // All other materials use their single palette (shimmer materials included).
                    guard let palette = FixturePixels.palettePointers[Int(material.rawValue)] else { continue }
                    color = palette[paletteIdx]
                }
                pixels[y * width + x] = color.littleEndian

                // Hazard marks (fire/lava/acid/burning pitch-oil boundaries against character)
                // Character position (lower-left) derived from cameraTarget
                let charWidth = FixtureCharacter.width
                let charHeight = FixtureCharacter.height
                let charX = frame.cameraTarget.x - charWidth / 2
                let charY = frame.cameraTarget.y - charHeight / 2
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

        // Draw character block (player) - matches old rasterize exactly
        // Character position = cameraTarget - (width/2, height/2)
        let charPos = frame.cameraTarget
        let charWidth = FixtureCharacter.width
        let charHeight = FixtureCharacter.height
        let charX = charPos.x - charWidth / 2
        let charY = charPos.y - charHeight / 2
        for dy in 0..<charHeight {
            for dx in 0..<charWidth {
                let x = charX + dx - camX + width / 2
                let y = height / 2 - 1 - charY - dy + camY
                guard (0..<width).contains(x), (0..<height).contains(y) else { continue }
                let color: UInt32 = 0xffe6e2b4
                pixels[y * width + x] = color.littleEndian
            }
        }

        // Hazard contrast (fire/lava/acid/burning pitch-oil boundaries against character) - matches old rasterize exactly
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
        let bytes = pixels.withUnsafeBytes { Array($0) }
        return LayerOutput(pixels: bytes, renderedChunks: renderedChunks, drawCalls: renderedChunks)
    }
}