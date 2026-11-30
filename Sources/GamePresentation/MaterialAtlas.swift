import Foundation
import SimulationCore

/// GPU tile atlas for material rendering.
/// Single 2D texture: 256×256 (16 materials × 16 frames max, each 16×16).
/// Row = material.rawValue, Column = animation frame (0 for static materials).
public struct MaterialAtlas: Sendable {
    public let pixels: [UInt8]  // 256×288×4 RGBA bytes (18 materials × 16 frames × 16×16 tiles)
    public let width: Int = 256
    public let height: Int = 288
    public let bytesPerRow: Int = 288 * 4
    
    /// Atlas holds 18 material rows (rows 0..17); covers all Material enum values.
    public static let rowCount: Int = 18
    
    /// Material row mapping (Material.rawValue -> atlas row)
    public static let materialRows: [Material: Int] = [
        .empty: 0,
        .solid: 1,
        .sand: 2,
        .water: 3,
        .fire: 4,
        .pitch: 5,
        .oil: 6,
        .steam: 7,
        .lava: 8,
        .acid: 9,
        .blood: 10,
        .slime: 11,
        .ice: 12,
        .gunpowder: 13,
        .gold: 14,
        .magicLiquid: 15,
        .sanctuaryWall: 16,
        .crystal: 17
    ]
    
    /// Materials that animate: 8 frames at 8 ticks/frame.
    public static let animatedMaterials: Set<Material> = [
        .water, .lava, .fire, .steam, .acid, .blood, .slime, .magicLiquid
    ]
    
    /// Shimmer materials (4-color palette cycling every 4 ticks).
    /// Note: Shimmer is NOT baked into atlas; applied at sample time via palette index offset.
    public static let shimmerMaterials: Set<Material> = [
        .water, .fire, .steam, .lava, .acid, .blood, .slime, .magicLiquid
    ]
    
    /// Shimmer period in ticks (4 ticks per palette index, 8 ticks full cycle).
    public static let shimmerPeriod: UInt64 = 8
    public static let shimmerHalf: UInt64 = 4
    
    /// Creates the atlas procedurally from FixturePixels palettes.
    public init() {
        var atlasPixels = [UInt8](repeating: 0, count: width * height * 4)
        
        // Build each material's tile(s).
        // Atlas holds 16 material rows (rows 0..15); rows beyond that don't fit.
        // `.empty` has a nil palette and is skipped (row stays transparent).
        for material in Material.allCases {
            guard let row = Self.materialRows[material] else { continue }
            guard row < Self.rowCount else { continue }
            let palette = Self.paletteForMaterial(material)
            guard !palette.isEmpty else { continue }
            
            // Number of frames: 8 for animated, 1 for static
            let frameCount = Self.animatedMaterials.contains(material) ? 8 : 1
            
            for frame in 0..<frameCount {
                // For animated materials, each frame has a different pattern
                // For static materials, all frames identical (frame 0 only used)
                let tilePixels = Self.generateTile(
                    material: material,
                    palette: palette,
                    frame: frame,
                    frameCount: frameCount
                )
                
                // Write tile into atlas at (row, frame)
                let tileX = frame * 16
                let tileY = row * 16
                Self.blitTile(tilePixels, into: &atlasPixels, atX: tileX, atY: tileY, atlasWidth: width)
            }
        }
        
        self.pixels = atlasPixels
    }
    
    /// Returns the base palette for a material (cold palette for pitch/oil).
    private static func paletteForMaterial(_ material: Material) -> [UInt32] {
        let idx = Int(material.rawValue)
        guard idx >= 0, idx < FixturePixels.palettePointers.count else {
            // sanctuaryWall (16) and crystal (17): fallback palettes
            switch material {
            case .sanctuaryWall:
                return FixturePixels.palettePointers[1]! // solid
            case .crystal:
                return FixturePixels.palettePointers[14]! // gold
            default:
                return []
            }
        }
        guard let palette = FixturePixels.palettePointers[idx] else { return [] }
        return palette
    }
    
    /// Generates a single 16×16 tile for a material/frame.
    /// Uses FixturePixels.paletteHash for deterministic variation within the tile.
    private static func generateTile(
        material: Material,
        palette: [UInt32],
        frame: Int,
        frameCount: Int
    ) -> [UInt32] {
        var tile = [UInt32](repeating: 0, count: 16 * 16)
        
        // For animated materials, offset the hash by frame to create animation
        // Static materials: frame always 0
        let frameOffset = Self.animatedMaterials.contains(material) ? frame : 0
        
        for ty in 0..<16 {
            for tx in 0..<16 {
                // World position within tile (used for hash variation)
                let worldX = tx
                let worldY = ty
                
                // Hash includes frame offset for animation
                var hash = FixturePixels.paletteHash(worldX, worldY, material)
                // Mix in frame for animated materials
                hash = hash &+ UInt32(truncatingIfNeeded: frameOffset * 0x9e3779b9)
                hash = hash &* 0x01000193
                
                let baseIdx = Int(hash & 3)
                
                // Shimmer not baked — applied at sample time
                let color = palette[baseIdx]
                tile[ty * 16 + tx] = color
            }
        }
        
        return tile
    }
    
    /// Blits a 16×16 tile into the atlas at the given position.
    private static func blitTile(
        _ tile: [UInt32],
        into atlas: inout [UInt8],
        atX: Int,
        atY: Int,
        atlasWidth: Int
    ) {
        let tileSize = 16
        for ty in 0..<tileSize {
            for tx in 0..<tileSize {
                let color = tile[ty * tileSize + tx]
                let atlasX = atX + tx
                let atlasY = atY + ty
                let byteIndex = (atlasY * atlasWidth + atlasX) * 4
                
                // Convert ABGR UInt32 to RGBA bytes (little-endian)
                atlas[byteIndex]     = UInt8((color >> 16) & 0xFF)  // R
                atlas[byteIndex + 1] = UInt8((color >> 8) & 0xFF)   // G
                atlas[byteIndex + 2] = UInt8(color & 0xFF)          // B
                atlas[byteIndex + 3] = UInt8((color >> 24) & 0xFF)  // A
            }
        }
    }
    
    /// Samples a single texel from the atlas (for CPU fallback / headless test).
    /// - Parameters:
    ///   - material: Material to sample
    ///   - frame: Animation frame (0..7 for animated, 0 for static)
    ///   - x, y: Position within 16×16 tile (0..15)
    /// - Returns: RGBA color as UInt32 (ABGR little-endian)
    public func sample(material: Material, frame: Int, x: Int, y: Int) -> UInt32 {
        guard let row = Self.materialRows[material] else { return 0 }
        let clampedFrame = Self.animatedMaterials.contains(material) ? (frame % 8) : 0
        let atlasX = clampedFrame * 16 + x
        let atlasY = row * 16 + y
        let byteIndex = (atlasY * width + atlasX) * 4
        
        guard byteIndex + 3 < pixels.count else { return 0 }
        let r = UInt32(pixels[byteIndex])
        let g = UInt32(pixels[byteIndex + 1])
        let b = UInt32(pixels[byteIndex + 2])
        let a = UInt32(pixels[byteIndex + 3])
        return (a << 24) | (r << 16) | (g << 8) | b
    }
    
    /// Returns the animation frame index for a material at a given tick.
    /// Animated materials: 8 frames at 8 ticks/frame = 64 tick cycle.
    /// Static materials: always 0.
    public static func animationFrame(for material: Material, tick: UInt64) -> Int {
        guard Self.animatedMaterials.contains(material) else { return 0 }
        return Int((tick / 8) % 8)
    }
    
    /// Returns the shimmer palette index offset for a material at a given tick.
    /// Shimmer cycles every 8 ticks (4 ticks per palette index).
    /// Only applies to shimmer materials (and burning pitch/oil handled separately).
    public static func shimmerOffset(for material: Material, tick: UInt64, isBurning: Bool = false) -> Int {
        // Burning pitch/oil also shimmer
        let shimmers = Self.shimmerMaterials.contains(material) || (isBurning && (material == .pitch || material == .oil))
        guard shimmers else { return 0 }
        return (tick % shimmerPeriod < shimmerHalf) ? 1 : 0
    }
    
    /// Samples a material pixel with animation frame and shimmer applied.
    /// Computes the palette index from world-coordinate hash (matching FixturePixels),
    /// then looks up directly in the palette for byte-for-byte headless parity.
    /// The atlas texture is only used by the GPU path; this CPU path samples palettes directly.
    public func sampleMaterial(
        material: Material,
        worldX: Int,
        worldY: Int,
        tick: UInt64,
        isBurning: Bool = false
    ) -> UInt32 {
        guard let row = Self.materialRows[material] else { return 0 }
        
        // Base palette index from hash (matches FixturePixels exactly)
        var hash = FixturePixels.paletteHash(worldX, worldY, material)
        let baseIdx = Int(hash & 3)
        
        // Shimmer offset (matches FixturePixels logic)
        let shimmerOffset = Self.shimmerOffset(for: material, tick: tick, isBurning: isBurning)
        let paletteIdx = (baseIdx + shimmerOffset) & 3
        
        // Look up directly in palette (not atlas tile) for byte-for-byte parity
        let palette = Self.paletteForMaterial(material)
        guard paletteIdx < palette.count else { return 0 }
        return palette[paletteIdx]
    }
}