import Foundation
import SimulationCore

/// Rasterizes the camera with RGBA rows ordered from top to bottom.
public enum FixturePixels {
    /// Shimmer period constants — single source of truth for all rasterization paths.
    public static let shimmerPeriod: UInt64 = 8
    public static let shimmerHalf: UInt64 = 4

    /// Lit 4-colour palette per material (ABGR little-endian UInt32), indexed by
    /// Material.rawValue, from `MaterialPresentation`. Pitch and oil hold their
    /// cold palette; .empty is nil.
    static let palettePointers: [[UInt32]?] = MaterialPresentation.table { $0.palette }

    /// Pale warm stone, so a sanctuary shell stands out from rock.
    static let sanctuaryWallPalette: [UInt32] = palettePointers[Int(Material.sanctuaryWall.rawValue)] ?? []

    /// Materials whose unlit cells shimmer, indexed by Material.rawValue, from
    /// `MaterialPresentation`. Burning cells use `shimmersWhileBurning`.
    public static let isShimmerMaterial: [Bool] = MaterialPresentation.table { $0.shimmers }

    /// Burning cells shimmer when the material shimmers or has a burning
    /// palette (pitch and oil). Indexed by Material.rawValue.
    private static let shimmersWhileBurning: [Bool] = MaterialPresentation.table {
        $0.shimmers || $0.burningPalette != nil
    }

    /// Lit cell colours, 4 per material: entry `rawValue * 4 + paletteIndex`.
    /// .empty (no palette) reads 0, so it draws nothing.
    private static let cellPaletteColors: [UInt32] = MaterialPresentation.all.flatMap {
        $0.palette ?? noPaletteColors
    }

    /// Burning cell colours, laid out like `cellPaletteColors`; a material
    /// without a burning palette looks as it does unlit.
    private static let burningCellPaletteColors: [UInt32] = MaterialPresentation.all.flatMap {
        $0.burningPalette ?? $0.palette ?? noPaletteColors
    }

    private static let noPaletteColors: [UInt32] = [0, 0, 0, 0]

    /// Overlay colours indexed by Material.rawValue.
    private static let overlayColors: [UInt32] = MaterialPresentation.table { $0.overlayColor }

    /// Emissive light per material, indexed by Material.rawValue: unlit, and
    /// burning (the burning light, else the unlit one).
    private static let emissiveLights: [MaterialPresentation.EmissiveLight?] =
        MaterialPresentation.table { $0.emissiveLight }
    private static let burningEmissiveLights: [MaterialPresentation.EmissiveLight?] =
        MaterialPresentation.table { $0.burningEmissiveLight ?? $0.emissiveLight }

    /// FNV-1a 32-bit hash of (worldX, worldY, material). Branchless, negative-safe, no allocations.
    @inline(__always)
    static func paletteHash(_ x: Int, _ y: Int, _ material: Material) -> UInt32 {
        var h: UInt32 = 0x811c9dc5
        h ^= UInt32(truncatingIfNeeded: x) &+ 0x9e3779b9
        h = h &* 0x01000193
        h ^= UInt32(truncatingIfNeeded: y) &+ 0x9e3779b9
        h = h &* 0x01000193
        h ^= UInt32(material.rawValue)
        h = h &* 0x01000193
        return h
    }

    /// Emissive light emitted by one occupied cell. Pure function of material
    /// ID and (for pitch/oil) the burning thermal state — never frame index or
    /// RNG, so replays stay deterministic. Returns (red, green, blue,
    /// intensity, radius) in 0...1 light units, or nil for non-emissive cells.
    public static func emissiveLight(material: Material, isBurning: Bool)
        -> (r: Float, g: Float, b: Float, intensity: Float, radius: Float)? {
        let index = Int(material.rawValue)
        return isBurning ? burningEmissiveLights[index] : emissiveLights[index]
    }

    /// Overlay colour for projectiles, debris and the blast flash, 0xAABBGGRR
    /// (memory R, G, B, A; byte 0 = R), the same byte order as the cell
    /// palettes. Read it only through `decodeMaterialColor`, `storeRGBA` or
    /// `.littleEndian` into a `[UInt32]` pixel buffer.
    public static func materialColor(_ material: Material) -> UInt32 {
        overlayColors[Int(material.rawValue)]
    }

    /// Decodes a 0xAABBGGRR colour to normalized RGB (0...1); r is the low byte.
    @inline(__always)
    public static func decodeMaterialColor(_ color: UInt32) -> SIMD3<Float> {
        let r = Float(color & 0xFF) / 255.0
        let g = Float((color >> 8) & 0xFF) / 255.0
        let b = Float((color >> 16) & 0xFF) / 255.0
        return SIMD3<Float>(r, g, b)
    }

    /// Reads pixel `pixel` of an RGBA byte buffer (4 bytes per pixel, byte 0 = R)
    /// as a 0xAABBGGRR colour.
    @inline(__always)
    public static func loadRGBA(_ buffer: [UInt8], pixel: Int) -> UInt32 {
        let offset = pixel * 4
        return UInt32(buffer[offset])
            | (UInt32(buffer[offset + 1]) << 8)
            | (UInt32(buffer[offset + 2]) << 16)
            | (UInt32(buffer[offset + 3]) << 24)
    }

    /// Writes a 0xAABBGGRR colour to pixel `pixel` of an RGBA byte buffer
    /// (4 bytes per pixel, byte 0 = R).
    @inline(__always)
    public static func storeRGBA(_ color: UInt32, into buffer: inout [UInt8], pixel: Int) {
        let offset = pixel * 4
        buffer[offset]     = UInt8(truncatingIfNeeded: color)
        buffer[offset + 1] = UInt8(truncatingIfNeeded: color >> 8)
        buffer[offset + 2] = UInt8(truncatingIfNeeded: color >> 16)
        buffer[offset + 3] = UInt8(truncatingIfNeeded: color >> 24)
    }

    /// Blast flash colour: the fire overlay colour.
    public static let blastFlashColor: UInt32 = materialColor(.fire)

    /// Age and alpha of a blast flash created at `flashTick`, seen at `frameTick`,
    /// or nil when `frameTick < flashTick` or the age reached
    /// `BlastFlash.maxLifetimeTicks`. alpha = 255 * (ttl - age) / ttl, truncating.
    public static func blastFlashFade(frameTick: UInt64, flashTick: UInt64) -> (age: Int, alpha: UInt8)? {
        guard frameTick >= flashTick else { return nil }
        let ttl = BlastFlash.maxLifetimeTicks
        let age = frameTick - flashTick
        guard age < ttl else { return nil }
        return (age: Int(age), alpha: UInt8(255 * (ttl - age) / ttl))
    }

    /// Source-over of `blastFlashColor` onto `destination` (both 0xAABBGGRR),
    /// per RGB channel: (flash * alpha + destination * (255 - alpha)) / 255,
    /// truncating; the result is opaque. The only per-channel blast flash
    /// arithmetic: `applyBlastFlash` calls it once per covered pixel.
    public static func blendBlastFlash(onto destination: UInt32, alpha: UInt8) -> UInt32 {
        let flashWeight = UInt32(alpha)
        let destinationWeight = 255 - flashWeight
        func channel(_ shift: UInt32) -> UInt32 {
            let flash = (blastFlashColor >> shift) & 0xff
            let existing = (destination >> shift) & 0xff
            return ((flash * flashWeight + existing * destinationWeight) / 255) << shift
        }
        return 0xff00_0000 | channel(0) | channel(8) | channel(16)
    }

    /// Blends the blast flash onto pixel `pixel` of an RGBA byte buffer:
    /// `loadRGBA`, then `blendBlastFlash(onto:alpha:)`, then `storeRGBA`.
    @inline(__always)
    public static func blendBlastFlash(rgba buffer: inout [UInt8], pixel: Int, alpha: UInt8) {
        storeRGBA(blendBlastFlash(onto: loadRGBA(buffer, pixel: pixel), alpha: alpha), into: &buffer, pixel: pixel)
    }

    /// Draws `flash` as seen at `frameTick` over an RGBA byte buffer of
    /// `columns` x `rows` pixels (row 0 on top) centered on the camera cell:
    /// the flash cells and, around each, the one-pixel shockwave ring that
    /// grows with the flash's age. Every pixel of their union is blended once,
    /// however many cells or rings cover it, so overlapping rings are no
    /// stronger than a single one. A cell whose own pixel is outside the
    /// viewport draws nothing, not even the part of its ring inside it.
    ///
    /// Blended on the CPU because Metal does not alpha-blend. The buffer's
    /// alpha is a lit flag, 255 = lit by the lighting pass, 0 = drawn unlit
    /// (used only by the exit band marker); no other value may be written.
    /// Presentation only: excluded from the snapshot digest and save format.
    ///
    /// Returns the pixels it blended, for a layer drawn at another resolution;
    /// nil when no flash is active.
    @discardableResult
    public static func applyBlastFlash(_ flash: BlastFlash, frameTick: UInt64, to rgba: inout [UInt8],
                                       columns: Int, rows: Int, cameraX: Int, cameraY: Int) -> BlastFlashCoverage? {
        guard !flash.cells.isEmpty,
              let fade = blastFlashFade(frameTick: frameTick, flashTick: flash.tick) else { return nil }
        precondition(columns > 0 && rows > 0 && rgba.count >= columns * rows * 4)

        let shockwaveRadius = fade.age * 8
        var offsets = [(dx: 0, dy: 0)]
        if shockwaveRadius > 0 {
            for dy in -shockwaveRadius...shockwaveRadius {
                for dx in -shockwaveRadius...shockwaveRadius {
                    let dist = hypot(Float(dx), Float(dy))
                    guard dist <= Float(shockwaveRadius), dist > Float(shockwaveRadius - 1) else { continue }
                    offsets.append((dx: dx, dy: dy))
                }
            }
        }

        // One bit per pixel, set once the pixel is blended.
        var blended = [UInt64](repeating: 0, count: (columns * rows + 63) / 64)
        for cell in flash.cells {
            let cx = cell.x - cameraX + columns / 2
            let cy = rows / 2 - 1 - cell.y + cameraY
            guard (0..<columns).contains(cx), (0..<rows).contains(cy) else { continue }
            for offset in offsets {
                let x = cx + offset.dx, y = cy + offset.dy
                guard (0..<columns).contains(x), (0..<rows).contains(y) else { continue }
                let pixel = y * columns + x
                let bit: UInt64 = 1 << UInt64(pixel % 64)
                guard blended[pixel / 64] & bit == 0 else { continue }
                blended[pixel / 64] |= bit
                blendBlastFlash(rgba: &rgba, pixel: pixel, alpha: fade.alpha)
            }
        }
        return BlastFlashCoverage(bits: blended, columns: columns, rows: rows, alpha: fade.alpha)
    }

    /// Single authoritative per-cell color for a material at a world position,
    /// tick, and thermal state. Reads the flat palette tables derived from
    /// `MaterialPresentation`: one multiply-add index, no per-material switch.
    /// A burning cell uses the material's burning palette and shimmers when the
    /// material has one (pitch and oil).
    ///
    /// Returns ABGR little-endian UInt32, fully opaque (alpha=255) for non-empty,
    /// 0 for .empty.
    @inline(__always)
    public static func cellColor(
        material: Material,
        isBurning: Bool,
        worldX: Int,
        worldY: Int,
        tick: UInt64
    ) -> UInt32 {
        let index = Int(material.rawValue)
        let baseIdx = Int(paletteHash(worldX, worldY, material) & 3)
        let shimmers = isBurning ? shimmersWhileBurning[index] : isShimmerMaterial[index]
        let shimmerOffset: Int = shimmers && tick % shimmerPeriod < shimmerHalf ? 1 : 0
        let slot = index &* 4 &+ ((baseIdx + shimmerOffset) & 3)
        return isBurning ? burningCellPaletteColors[slot] : cellPaletteColors[slot]
    }

    /// The background prefill, packed like the pixel buffers below: pixel
    /// (col, row) shows world cell (originX + col, topY - row).
    static func backgroundPixels(width: Int, height: Int, originX: Int, topY: Int,
                                 source: BackgroundBiomeSource) -> [UInt32] {
        let count = width * height
        var bytes = [UInt8](repeating: 0, count: count * 4)
        BackgroundPattern.fill(&bytes, width: width, height: height, originX: originX, topY: topY, source: source)
        return [UInt32](unsafeUninitializedCapacity: count) { buffer, initializedCount in
            bytes.withUnsafeBytes { UnsafeMutableRawBufferPointer(buffer).copyMemory(from: $0) }
            initializedCount = count
        }
    }

    /// Counts chunks with at least one nonempty cell in the camera.
    public static func rasterize(snapshot: SimulationSnapshot, viewport: FixtureViewport,
                                 character: FixtureCharacter? = nil,
                                 creatures: [Creature] = [], pickups: [PickupEntity] = [],
                                 boss: BossEncounter? = nil,
                                 frame: UInt64 = 0, background: BackgroundBiomeSource = .none)
        -> (pixels: [UInt8], renderedChunks: Int) {
        let width = viewport.columns
        let height = viewport.rows
        var pixels = backgroundPixels(width: width, height: height, originX: viewport.center.x - width / 2,
                                      topY: viewport.center.y + height / 2 - 1, source: background)
        let player = character?.position
        var hazardMarks: [PlayerOverlay.Mark] = []
        var renderedChunks = 0
        let visibleChunks = viewport.visibleChunks
        for chunk in snapshot.fullChunks where visibleChunks.contains(chunk.position) {
            var chunkVisible = false
            for (index, material) in chunk.cells.enumerated() where material != .empty {
                let worldX = chunk.position.x * Simulation.chunkWidth + index % Simulation.chunkWidth
                let worldY = chunk.position.y * Simulation.chunkWidth + index / Simulation.chunkWidth
                let x = worldX - viewport.center.x + width / 2
                let y = height / 2 - 1 - worldY + viewport.center.y
                guard (0..<width).contains(x), (0..<height).contains(y) else { continue }
                chunkVisible = true
                // Only pitch/oil consult the thermal state for color; skip the read otherwise.
                let isPitchOrOil = material == .pitch || material == .oil
                let isBurning = isPitchOrOil ? chunk.thermalStates[index].isBurning : false

                let color = FixturePixels.cellColor(
                    material: material,
                    isBurning: isBurning,
                    worldX: worldX,
                    worldY: worldY,
                    tick: frame
                )

                pixels[y * width + x] = color.littleEndian
                if let player,
                   PlayerOverlay.isMarkCell(material: material, isBurning: isBurning,
                                            worldX: worldX, worldY: worldY, player: player) {
                    hazardMarks.append(.init(index: y * width + x, parity: (worldX ^ worldY) & 1))
                }
            }
            if chunkVisible { renderedChunks += 1 }
        }
        if let player {
            PlayerOverlay.drawBlock(at: player, into: &pixels, width: width, height: height,
                                    camX: viewport.center.x, camY: viewport.center.y)
            PlayerOverlay.drawMarks(hazardMarks, into: &pixels, width: width, height: height)
        }

        // Draw projectiles on top of everything (single pixel tinted by primary material).
        for projectile in snapshot.projectiles {
            let cell = projectile.position.cell()
            let x = cell.x - viewport.center.x + width / 2
            let y = height / 2 - 1 - cell.y + viewport.center.y
            guard (0..<width).contains(x), (0..<height).contains(y) else { continue }
            let material = RecipeRegistry.blueprintById[projectile.blueprintId]?.primaryMaterial ?? .empty
            let color = materialColor(material)
            pixels[y * width + x] = color.littleEndian
        }

        // Draw debris particles on top of projectiles (single pixel tinted by material).
        // Sort by ID for deterministic order-independence.
        for particle in snapshot.debris.sorted(by: { $0.id < $1.id }) {
            let cell = particle.cell
            let x = cell.x - viewport.center.x + width / 2
            let y = height / 2 - 1 - cell.y + viewport.center.y
            guard (0..<width).contains(x), (0..<height).contains(y) else { continue }
            let color = materialColor(particle.material)
            pixels[y * width + x] = color.littleEndian
        }

        // Draw creatures in per-kind palette colors (from speciesCatalog paletteKey).
        // Brighter when attacking.
        for creature in creatures where creature.alive {
            let base = creatureColor(kind: creature.kind)
            let color: UInt32 = creature.state == .attack ? lighter(color: base) : base
            for dy in 0..<creature.height {
                for dx in 0..<creature.width {
                    let x = creature.position.x + dx - viewport.center.x + width / 2
                    let y = height / 2 - 1 - creature.position.y - dy + viewport.center.y
                    guard (0..<width).contains(x), (0..<height).contains(y) else { continue }
                    pixels[y * width + x] = color.littleEndian
                }
            }
        }

        // Draw the boss over creatures.
        drawBoss(boss.flatMap(RenderBoss.init), into: &pixels, width: width, height: height,
                 camX: viewport.center.x, camY: viewport.center.y)

        // Draw loot pickup glyphs on top of creatures, ascending id.
        drawPickups(RenderPickup.make(pickups), into: &pixels, width: width, height: height,
                    camX: viewport.center.x, camY: viewport.center.y)

        // Blast flash over everything drawn so far.
        var rgba = pixels.withUnsafeBytes { Array($0) }
        applyBlastFlash(snapshot.blastFlash, frameTick: snapshot.tick, to: &rgba, columns: width, rows: height,
                        cameraX: viewport.center.x, cameraY: viewport.center.y)
        return (rgba, renderedChunks)
    }

    /// Rasterizes a single chunk into a 64x64 RGBA pixel buffer.
    /// Matches `rasterize` material coloring for the chunk's cells exactly.
    /// Pixels are ordered top-to-bottom (row 0 = top of chunk = localY 63),
    /// alpha=255 for every cell (empty cells show `background`).
    /// Returns exactly 64*64*4 = 16384 bytes.
    public static func rasterizeChunk(
        chunk: ChunkSnapshot,
        frame: UInt64,
        background: BackgroundBiomeSource = .none
    ) -> [UInt8] {
        let width = Simulation.chunkWidth
        let height = Simulation.chunkWidth

        let cx = chunk.position.x
        let cy = chunk.position.y

        // Start with the background, fully opaque.
        var pixels = backgroundPixels(width: width, height: height, originX: cx * Simulation.chunkWidth,
                                      topY: cy * Simulation.chunkWidth + Simulation.chunkWidth - 1,
                                      source: background)

        for (index, material) in chunk.cells.enumerated() where material != .empty {
            let localX = index % Simulation.chunkWidth
            let localY = index / Simulation.chunkWidth
            let worldX = cx * Simulation.chunkWidth + localX
            let worldY = cy * Simulation.chunkWidth + localY

            // Chunk-local coordinates, top-to-bottom:
            // row 0 = top of chunk = localY 63
            let sx = localX
            let sy = Simulation.chunkWidth - 1 - localY

            let isPitchOrOil = material == .pitch || material == .oil
            let isBurning = isPitchOrOil ? chunk.thermalStates[index].isBurning : false

            let color = FixturePixels.cellColor(
                material: material,
                isBurning: isBurning,
                worldX: worldX,
                worldY: worldY,
                tick: frame
            )

            pixels[sy * width + sx] = color.littleEndian
        }

        return pixels.withUnsafeBytes { Array($0) }
    }

    /// Rasterizes the camera with RGBA rows ordered from top to bottom.
    public static func rgba(snapshot: SimulationSnapshot, viewport: FixtureViewport, frame: UInt64 = 0) -> [UInt8] {
        rasterize(snapshot: snapshot, viewport: viewport, character: nil, frame: frame).pixels
    }

    /// Emissive+player light map with full-intensity radii and smooth fades to
    /// twice each radius, same dimensions as the rasterized frame. Each texel holds
    /// accumulated light color (RGB, 0..255) with alpha 255 when lit, else 0.
    ///
    /// Pure function of material IDs, thermal burning state, cell positions, and
    /// the character position — never frame index or RNG — so replays are
    /// deterministic. Presentation-only: reads the immutable snapshot, never mutates it.
    ///
    /// `residentChunks` is the snapshot's residency mask (nil for a world
    /// without one); the glint treats a cell outside it as unknown.
    public static func lightMap(snapshot: SimulationSnapshot, viewport: FixtureViewport,
                                character: FixtureCharacter? = nil,
                                residentChunks: Set<ChunkPosition>? = nil) -> [UInt8] {
        let sources = LightingPass.fixtureLightSources(
            snapshot: snapshot,
            viewport: viewport,
            character: character
        )
        return LightingPass.lightMap(
            lightSources: sources,
            snapshot: snapshot,
            viewport: viewport,
            residentChunks: residentChunks
        )
    }

    /// Applies a precomputed light map onto base RGBA pixels in place.
    /// Formula per channel: out = base * clamp(ambient + light, 0, maxBrightness),
    /// rounded to the nearest byte, so light brightens a pixel up to its own
    /// base colour and never adds glow on top of it. Alpha is unchanged.
    /// Matches `noirpxLit` in `LightingShaderSource.metal`, which the
    /// MetalRenderer fragment shader uses.
    public static func applyLightMap(to basePixels: inout [UInt8],
                                     lightMap: [UInt8],
                                     width: Int,
                                     height: Int,
                                     ambient: Float) {
        precondition(basePixels.count >= width * height * 4)
        precondition(lightMap.count >= width * height * 4)
        precondition(ambient.isFinite)
        let pixelCount = width * height
        for i in 0..<pixelCount {
            let offset = i * 4
            for channel in offset..<(offset + 3) {
                basePixels[channel] = lit(basePixels[channel], light: Float(lightMap[channel]) / 255, ambient: ambient)
            }
            // alpha unchanged
        }
    }

    /// One colour channel under `light` (0...1): base * clamp(ambient + light, 0,
    /// maxBrightness), rounded to the nearest byte.
    @inline(__always)
    static func lit(_ base: UInt8, light: Float, ambient: Float) -> UInt8 {
        let factor = min(max(ambient + light, 0), LightingPass.maxBrightness)
        return UInt8(min(255, (Float(base) * factor).rounded(.toNearestOrEven)))
    }

    /// Returns the base palette color for a creature kind.
    /// Colors are 0xAABBGGRR (byte 0 = R, byte 1 = G, byte 2 = B, byte 3 = A).
    public static func creatureColor(kind: Creature.Kind) -> UInt32 {
        switch kind {
        case .crawler:      return 0xff776655  // RGB (85, 102, 119)
        case .basher:       return 0xff114488  // RGB (136, 68, 17)
        case .scuttler:     return 0xff2288cc  // RGB (204, 136, 34)
        case .bounder:      return 0xffaa4477  // RGB (119, 68, 170)
        case .skitter:      return 0xff3344dd  // RGB (221, 68, 51)
        case .emberwing:    return 0xff0077ff  // RGB (255, 119, 0)
        case .slimeskimmer: return 0xff66cc00  // RGB (0, 204, 102)
        case .crystalstalker: return 0xff88aa44 // RGB (68, 170, 136)
        case .spitling:     return 0xff3333ff  // RGB (255, 51, 51)
        case .chargeshade:  return 0xff993366  // RGB (102, 51, 153)
        case .burstback:    return 0xff0066cc  // RGB (204, 102, 0)
        case .turretmoth:   return 0xff336699  // RGB (153, 102, 51)
        case .healmender:   return 0xff99cc33  // RGB (51, 204, 153)
        case .cowardmite:   return 0xff55aaff  // RGB (255, 170, 85)
        case .suicidegrub:  return 0xff6600cc  // RGB (204, 0, 102)
        case .smallWorm:    return 0xff336666  // RGB (102, 102, 51)
        case .largeWorm:    return 0xff333399  // RGB (153, 51, 51)
        case .broodmaw:     return 0xff669933  // RGB (51, 153, 102)
        case .broodmite:    return 0xff339966  // RGB (102, 153, 51)
        case .splitwing:    return 0xff9933cc  // RGB (204, 51, 153)
        case .splitling:    return 0xffcc6633  // RGB (51, 102, 204)
        case .hexmage:      return 0xffff44ff  // RGB (255, 68, 255)
        @unknown default:
            fatalError("Unknown creature kind: \(kind)")
        }
    }

    /// Draws pickup glyphs in array order as opaque pixels. Shared by
    /// `rasterize` and `rasterizeFromRenderFrame`; `CreaturePass` writes the
    /// same colors as bytes so the RenderGraph composite stays identical.
    static func drawPickups(_ pickups: [RenderPickup], into pixels: inout [UInt32],
                            width: Int, height: Int, camX: Int, camY: Int) {
        for pickup in pickups {
            for cell in pickup.glyph {
                let x = pickup.position.x + cell.dx - camX + width / 2
                let y = height / 2 - 1 - pickup.position.y - cell.dy + camY
                guard (0..<width).contains(x), (0..<height).contains(y) else { continue }
                pixels[y * width + x] = cell.color.littleEndian
            }
        }
    }

    /// Draws the boss as opaque pixels. Shared by `rasterize` and
    /// `rasterizeFromRenderFrame`; `CreaturePass` writes the same cells as bytes.
    private static func drawBoss(_ boss: RenderBoss?, into pixels: inout [UInt32],
                                 width: Int, height: Int, camX: Int, camY: Int) {
        boss?.draw(columns: width, rows: height, cameraX: camX, cameraY: camY) { pixel, color in
            pixels[pixel] = color.littleEndian
        }
    }

    /// Returns a brighter variant of the given 0xAABBGGRR color (used when attacking).
    /// Color format: byte 0 = R, byte 1 = G, byte 2 = B, byte 3 = A.
    public static func lighter(color: UInt32) -> UInt32 {
        let a = (color >> 24) & 0xff
        let r = min(255, Int(color & 0xff) + 40)
        let g = min(255, Int((color >> 8) & 0xff) + 40)
        let b = min(255, Int((color >> 16) & 0xff) + 40)
        return (a << 24) | (UInt32(b) << 16) | (UInt32(g) << 8) | UInt32(r)
    }

    /// Computes light map from RenderFrame light sources. `residentChunks` is
    /// the snapshot's residency mask (nil for a world without one); the glint
    /// treats a cell outside it as unknown.
    public static func lightMapFromRenderFrame(
        renderFrame: RenderFrame,
        viewport: FixtureViewport,
        camera: RenderCamera? = nil,
        snapshot: SimulationSnapshot? = nil,
        residentChunks: Set<ChunkPosition>?
    ) -> [UInt8] {
        LightingPass.lightMap(
            lightSources: renderFrame.lightSources,
            snapshot: snapshot,
            viewport: viewport,
            camera: camera,
            residentChunks: residentChunks
        )
    }

    /// Rasterizes a frame from RenderFrame data (material + character + projectiles + debris + creatures + blastFlash).
    /// Uses the snapshot for material rendering and RenderFrame for presentation-only elements.
    /// Matches FixturePixels.rasterize exactly for byte-for-byte parity.
    public static func rasterizeFromRenderFrame(
        renderFrame: RenderFrame,
        viewport: FixtureViewport,
        camera: RenderCamera,
        snapshot: SimulationSnapshot? = nil
    ) -> (pixels: [UInt8], renderedChunks: Int) {
        let width = viewport.columns
        let height = viewport.rows
        var hazardMarks: [PlayerOverlay.Mark] = []
        var renderedChunks = 0
        let visibleChunks = viewport.visibleChunks
        let camX = Int(camera.position.x.rounded())
        let camY = Int(camera.position.y.rounded())
        let player = PlayerOverlay.origin(cameraTarget: renderFrame.camera.targetCenter)
        var pixels = backgroundPixels(width: width, height: height, originX: camX - width / 2,
                                      topY: camY + height / 2 - 1, source: renderFrame.background)

        // Render material from visible chunks using snapshot data (for Phase 1 parity)
        if let snapshot = snapshot {
            for chunk in snapshot.fullChunks where visibleChunks.contains(chunk.position) {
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

                    let color = FixturePixels.cellColor(
                        material: material,
                        isBurning: isBurning,
                        worldX: worldX,
                        worldY: worldY,
                        tick: renderFrame.tick
                    )

                    pixels[y * width + x] = color.littleEndian
                    if PlayerOverlay.isMarkCell(material: material, isBurning: isBurning,
                                                worldX: worldX, worldY: worldY, player: player) {
                        hazardMarks.append(.init(index: y * width + x, parity: (worldX ^ worldY) & 1))
                    }
                }
                if chunkVisible { renderedChunks += 1 }
            }
        }

        PlayerOverlay.drawBlock(at: player, into: &pixels, width: width, height: height, camX: camX, camY: camY)
        PlayerOverlay.drawMarks(hazardMarks, into: &pixels, width: width, height: height)

        // Draw projectiles on top of everything (single pixel tinted by primary material).
        for projectile in renderFrame.projectiles {
            let cell = projectile.position.cell()
            let x = cell.x - camX + width / 2
            let y = height / 2 - 1 - cell.y + camY
            guard (0..<width).contains(x), (0..<height).contains(y) else { continue }
            let material = RecipeRegistry.blueprintById[projectile.blueprintId]?.primaryMaterial ?? .empty
            let color = materialColor(material)
            pixels[y * width + x] = color.littleEndian
        }

        // Draw debris particles on top of projectiles (single pixel tinted by material).
        // Sort by ID for deterministic order-independence.
        for particle in renderFrame.debris.sorted(by: { $0.id < $1.id }) {
            let cell = particle.cell
            let x = cell.x - camX + width / 2
            let y = height / 2 - 1 - cell.y + camY
            guard (0..<width).contains(x), (0..<height).contains(y) else { continue }
            let color = materialColor(particle.material)
            pixels[y * width + x] = color.littleEndian
        }

        // Draw creatures from RenderFrame - matches old rasterize inline loop (no hitFlash hazard marks)
        for creature in renderFrame.creatures {
            let species = species(for: creature.kind)
            let w = species.width
            let h = species.height
            // Old rasterize: creature.position is lower-left, loop dy 0..<height, dx 0..<width
            // Position matches: x = creature.position.x + dx - viewport.center.x + width/2
            // y = height/2 - 1 - creature.position.y - dy + viewport.center.y
            let baseColor = FixturePixels.creatureColor(kind: creature.kind)
            // Old: brighter when attacking (creature.animationState == .attack)
            let color = creature.animationState == .attack ? FixturePixels.lighter(color: baseColor) : baseColor
            for dy in 0..<h {
                for dx in 0..<w {
                    let x = creature.position.x + dx - camX + width / 2
                    let y = height / 2 - 1 - creature.position.y - dy + camY
                    guard (0..<width).contains(x), (0..<height).contains(y) else { continue }
                    pixels[y * width + x] = color.littleEndian
                }
            }
            // Note: Old rasterize does NOT add hitFlash hazard marks for creatures.
        }

        // Draw the boss over creatures - matches rasterize.
        drawBoss(renderFrame.boss, into: &pixels, width: width, height: height, camX: camX, camY: camY)

        // Draw loot pickup glyphs on top of creatures - matches rasterize.
        drawPickups(renderFrame.pickups, into: &pixels, width: width, height: height, camX: camX, camY: camY)

        // Blast flash over everything drawn so far - matches rasterize.
        var rgba = pixels.withUnsafeBytes { Array($0) }
        applyBlastFlash(renderFrame.blastFlash, frameTick: renderFrame.tick, to: &rgba, columns: width, rows: height,
                        cameraX: camX, cameraY: camY)
        return (rgba, renderedChunks)
    }
}
