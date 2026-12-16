import Foundation
import SimulationCore

/// Rasterizes the camera with RGBA rows ordered from top to bottom.
public enum FixturePixels {
    /// 4-color palettes per material (ABGR little-endian UInt32), indexed by Material.rawValue (every material).
    /// For pitch and oil, two sub-palettes are provided (cold/burning); others use a single palette.
    /// All palette counts are 4 (power of 2) for fast masking.
    private static let solidPalette: [UInt32] = [
        0xff8b7970, 0xff948279, 0xff7a6d64, 0xff82756c
    ]
    /// Pale warm stone, so a sanctuary shell stands out from rock.
    static let sanctuaryWallPalette: [UInt32] = [
        0xffa9b4c2, 0xffb3bdca, 0xff98a4b4, 0xffa1acbb
    ]
    private static let sandPalette: [UInt32] = [
        0xff6dc1eb, 0xff7acae6, 0xff5db3dc, 0xff65b8e1
    ]
    private static let waterPalette: [UInt32] = [
        0xffe09c42, 0xffe8a852, 0xffd48e38, 0xffdc9548
    ]
    private static let firePalette: [UInt32] = [
        0xff3269ff, 0xff4a7aff, 0xff2a5ae6, 0xff3c6eff
    ]
    static let pitchColdPalette: [UInt32] = [
        0xffad5983, 0xffb8648e, 0xffa24e78, 0xffa8567d
    ]
    static let pitchBurningPalette: [UInt32] = [
        0xff44baff, 0xff5ac4ff, 0xff3ab0f0, 0xff4eb3f7
    ]
    static let oilColdPalette: [UInt32] = [
        0xff438c9b, 0xff4e97a6, 0xff3a8190, 0xff408996
    ]
    static let oilBurningPalette: [UInt32] = [
        0xff37aaff, 0xff4db4ff, 0xff2da0e6, 0xff42aaff
    ]
    private static let steamPalette: [UInt32] = [
        0xffe8e8ff, 0xfff0f0ff, 0xffdcdcff, 0xffe2e2ff
    ]
    private static let lavaPalette: [UInt32] = [
        0xff3344ff, 0xff4455ff, 0xff2d3de6, 0xff3b4aff
    ]
    private static let acidPalette: [UInt32] = [
        0xff33cc55, 0xff44d466, 0xff2dc34d, 0xff3fc95a
    ]
    private static let bloodPalette: [UInt32] = [
        0xff332288, 0xff443399, 0xff2d1e7a, 0xff3a2a8f
    ]
    private static let slimePalette: [UInt32] = [
        0xff55dd88, 0xff66e399, 0xff4dd37e, 0xff5ad885
    ]
    private static let icePalette: [UInt32] = [
        0xffeeddaa, 0xfff2e2b3, 0xffe4d2a0, 0xffebdfad
    ]
    private static let gunpowderPalette: [UInt32] = [
        0xff555555, 0xff5e5e5e, 0xff4d4d4d, 0xff535353
    ]
    private static let goldPalette: [UInt32] = [
        0xff33ccff, 0xff44d4ff, 0xff2dc3f0, 0xff3fc9f7
    ]
    private static let magicLiquidPalette: [UInt32] = [
        0xffcc3399, 0xffd444a4, 0xffc22e90, 0xffcb3a9c
    ]
    private static let corpsePalette: [UInt32] = [
        0xff3a3a8c, 0xff34347e, 0xff40409a, 0xff383886
    ]
    private static let bonePalette: [UInt32] = [
        0xffd8e4ec, 0xffcfdce4, 0xffe0eaf0, 0xffd4e0e8
    ]
    private static let ashPalette: [UInt32] = [
        0xff7a7d80, 0xff72757a, 0xff82858a, 0xff787b7e
    ]

    /// Shimmer period constants — single source of truth for all rasterization paths.
    public static let shimmerPeriod: UInt64 = 8
    public static let shimmerHalf: UInt64 = 4

    /// All material cases for table construction.
    private static let allMaterials = Material.allCases

    /// Palette arrays indexed by Material.rawValue (one entry per Material.allCases).
    /// Pitch/oil use their cold palette here; burning handled in cellColor.
    /// crystal (17) uses gold palette.
    /// .empty (0) stays nil.
    static let palettePointers: [[UInt32]?] = {
        var arr = [[UInt32]?](repeating: nil, count: allMaterials.count)
        arr[Int(Material.solid.rawValue)] = solidPalette
        arr[Int(Material.sand.rawValue)] = sandPalette
        arr[Int(Material.water.rawValue)] = waterPalette
        arr[Int(Material.fire.rawValue)] = firePalette
        arr[Int(Material.pitch.rawValue)] = pitchColdPalette   // cold; burning handled in cellColor
        arr[Int(Material.oil.rawValue)] = oilColdPalette       // cold; burning handled in cellColor
        arr[Int(Material.steam.rawValue)] = steamPalette
        arr[Int(Material.lava.rawValue)] = lavaPalette
        arr[Int(Material.acid.rawValue)] = acidPalette
        arr[Int(Material.blood.rawValue)] = bloodPalette
        arr[Int(Material.slime.rawValue)] = slimePalette
        arr[Int(Material.ice.rawValue)] = icePalette
        arr[Int(Material.gunpowder.rawValue)] = gunpowderPalette
        arr[Int(Material.gold.rawValue)] = goldPalette
        arr[Int(Material.magicLiquid.rawValue)] = magicLiquidPalette
        arr[Int(Material.sanctuaryWall.rawValue)] = sanctuaryWallPalette
        arr[Int(Material.crystal.rawValue)] = goldPalette
        arr[Int(Material.corpse.rawValue)] = corpsePalette
        arr[Int(Material.bone.rawValue)] = bonePalette
        arr[Int(Material.ash.rawValue)] = ashPalette
        // .empty stays nil
        return arr
    }()

    /// Materials that shimmer (liquids + fire + magicLiquid). Indexed by Material.rawValue.
    /// Burning pitch/oil also shimmer — handled in cellColor via isBurning.
    /// sanctuaryWall, crystal, corpse, bone, ash, solid, sand, ice, gunpowder, gold, pitch, oil, empty = false
    public static let isShimmerMaterial: [Bool] = {
        var arr = [Bool](repeating: false, count: allMaterials.count)
        arr[Int(Material.water.rawValue)] = true
        arr[Int(Material.fire.rawValue)] = true
        arr[Int(Material.steam.rawValue)] = true
        arr[Int(Material.lava.rawValue)] = true
        arr[Int(Material.acid.rawValue)] = true
        arr[Int(Material.blood.rawValue)] = true
        arr[Int(Material.slime.rawValue)] = true
        arr[Int(Material.magicLiquid.rawValue)] = true
        return arr
    }()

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
        switch material {
        case .fire:
            return (1.00, 0.45, 0.10, 0.08, 8)
        case .lava:
            return (1.00, 0.35, 0.05, 0.05, 6)
        case .pitch where isBurning:
            return (1.00, 0.60, 0.20, 0.08, 8)
        case .oil where isBurning:
            return (1.00, 0.60, 0.20, 0.08, 8)
        case .magicLiquid:
            return (0.70, 0.20, 1.00, 0.08, 6)
        default:
            return nil
        }
    }

    /// Overlay colour for projectiles, debris and the blast flash, 0xAABBGGRR
    /// (memory R, G, B, A; byte 0 = R), the same byte order as the cell
    /// palettes. Read it only through `decodeMaterialColor`, `storeRGBA` or
    /// `.littleEndian` into a `[UInt32]` pixel buffer.
    public static func materialColor(_ material: Material) -> UInt32 {
        switch material {
        case .empty:         return 0xffffffff  // RGB (255, 255, 255)
        case .solid:         return 0xff808080  // RGB (128, 128, 128)
        case .sand:          return 0xff3fd0f4  // RGB (244, 208, 63)
        case .water:         return 0xffdb9834  // RGB (52, 152, 219)
        case .fire:          return 0xff3c4ce7  // RGB (231, 76, 60)
        case .pitch:         return 0xff2c2c2c  // RGB (44, 44, 44)
        case .oil:           return 0xff438c9b  // RGB (155, 140, 67)
        case .steam:         return 0xffe8e8ff  // RGB (255, 232, 232)
        case .lava:          return 0xff3344ff  // RGB (255, 68, 51)
        case .acid:          return 0xff33cc55  // RGB (85, 204, 51)
        case .blood:         return 0xff332288  // RGB (136, 34, 51)
        case .slime:         return 0xff55dd88  // RGB (136, 221, 85)
        case .ice:           return 0xffeeddaa  // RGB (170, 221, 238)
        case .gunpowder:     return 0xff555555  // RGB (85, 85, 85)
        case .gold:          return 0xff33ccff  // RGB (255, 204, 51)
        case .magicLiquid:   return 0xffcc3399  // RGB (153, 51, 204)
        case .sanctuaryWall: return 0xff808080  // RGB (128, 128, 128)
        case .crystal:       return 0xffff6699  // RGB (153, 102, 255)
        case .corpse:        return 0xff3a3a8c  // RGB (140, 58, 58)
        case .bone:          return 0xffd8e4ec  // RGB (236, 228, 216)
        case .ash:           return 0xff7a7d80  // RGB (128, 125, 122)
        }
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
    /// arithmetic: every flash renderer calls it.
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

    /// Single authoritative per-cell color for a material at a world position,
    /// tick, and thermal state. Exhaustive over Material.allCases so the
    /// compiler enforces coverage when new materials are added.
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
        let baseIdx = Int(paletteHash(worldX, worldY, material) & 3)
        let shimmers = isShimmerMaterial[Int(material.rawValue)]
            || (isBurning && (material == .pitch || material == .oil))
        let shimmerOffset: Int = shimmers && tick % shimmerPeriod < shimmerHalf ? 1 : 0
        let paletteIdx = (baseIdx + shimmerOffset) & 3

        switch material {
        case .empty:
            return 0
        case .solid:
            return solidPalette[paletteIdx]
        case .sand:
            return sandPalette[paletteIdx]
        case .water:
            return waterPalette[paletteIdx]
        case .fire:
            return firePalette[paletteIdx]
        case .pitch:
            return isBurning ? pitchBurningPalette[paletteIdx] : pitchColdPalette[paletteIdx]
        case .oil:
            return isBurning ? oilBurningPalette[paletteIdx] : oilColdPalette[paletteIdx]
        case .steam:
            return steamPalette[paletteIdx]
        case .lava:
            return lavaPalette[paletteIdx]
        case .acid:
            return acidPalette[paletteIdx]
        case .blood:
            return bloodPalette[paletteIdx]
        case .slime:
            return slimePalette[paletteIdx]
        case .ice:
            return icePalette[paletteIdx]
        case .gunpowder:
            return gunpowderPalette[paletteIdx]
        case .gold:
            return goldPalette[paletteIdx]
        case .magicLiquid:
            return magicLiquidPalette[paletteIdx]
        case .sanctuaryWall:
            return sanctuaryWallPalette[paletteIdx]
        case .crystal:
            // Uses gold palette (same as screen path today)
            return goldPalette[paletteIdx]
        case .corpse:
            return corpsePalette[paletteIdx]
        case .bone:
            return bonePalette[paletteIdx]
        case .ash:
            return ashPalette[paletteIdx]
        }
    }

    /// Counts chunks with at least one nonempty cell in the camera.
    public static func rasterize(snapshot: SimulationSnapshot, viewport: FixtureViewport,
                                 character: FixtureCharacter? = nil,
                                 creatures: [Creature] = [], pickups: [PickupEntity] = [],
                                 frame: UInt64 = 0)
        -> (pixels: [UInt8], renderedChunks: Int) {
        let width = viewport.columns
        let height = viewport.rows
        func luminance(_ base: UInt32) -> Double {
            func linear(_ component: UInt32) -> Double {
                let value = Double(component) / 255
                return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(base & 0xff)
                + 0.7152 * linear((base >> 8) & 0xff)
                + 0.0722 * linear((base >> 16) & 0xff)
        }
        var pixels = [UInt32](repeating: UInt32(0xff1f140f).littleEndian, count: width * height)
        var hazardMarks: [(index: Int, parity: Int)] = []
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
                if let character {
                    let p = character.position
                    let inside = character.contains(.init(x: worldX, y: worldY))
                    let pitchEdge = material == .pitch
                        && ((worldX >= p.x && worldX < p.x + FixtureCharacter.width
                             && (worldY == p.y - 1 || worldY == p.y + FixtureCharacter.height))
                            || (worldY >= p.y && worldY < p.y + FixtureCharacter.height
                                && (worldX == p.x - 1 || worldX == p.x + FixtureCharacter.width)))
                    if (inside && material == .fire)
                        || ((inside || pitchEdge) && (material == .oil || material == .pitch)
                            && chunk.thermalStates[index].isBurning) {
                        hazardMarks.append((y * width + x, (worldX ^ worldY) & 1))
                    }
                }
            }
            if chunkVisible { renderedChunks += 1 }
        }
        if let character {
            for dy in 0..<FixtureCharacter.height {
                for dx in 0..<FixtureCharacter.width {
                    let x = character.position.x + dx - viewport.center.x + width / 2
                    let y = height / 2 - 1 - character.position.y - dy + viewport.center.y
                    guard (0..<width).contains(x), (0..<height).contains(y) else { continue }
                    let color: UInt32 = 0xffe6e2b4
                    pixels[y * width + x] = color.littleEndian
                }
            }
            // Give boundary cells contrast against visible non-hazard neighbors; checker the interior.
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

        // Draw loot pickup glyphs on top of creatures, ascending id.
        drawPickups(RenderPickup.make(pickups), into: &pixels, width: width, height: height,
                    camX: viewport.center.x, camY: viewport.center.y)

        // Blast flash overlay (presentation only): age-based fade + shockwave
        // ring, alpha-composited over existing pixels on the CPU because Metal
        // does not alpha-blend. Composite alpha is a lit flag, 255 = lit by the
        // lighting pass, 0 = drawn unlit (used only by the exit band marker); no
        // other value may be written.
        // Excluded from the snapshot digest and save format.
        if let fade = blastFlashFade(frameTick: snapshot.tick, flashTick: snapshot.blastFlash.tick),
           !snapshot.blastFlash.cells.isEmpty {
            let shockwaveRadius = Float(fade.age) * 8.0
            for cell in snapshot.blastFlash.cells {
                let cx = cell.x - viewport.center.x + width / 2
                let cy = height / 2 - 1 - cell.y + viewport.center.y
                guard (0..<width).contains(cx), (0..<height).contains(cy) else { continue }
                let index = cy * width + cx
                pixels[index] = blendBlastFlash(onto: UInt32(littleEndian: pixels[index]), alpha: fade.alpha).littleEndian
                // Shockwave ring: outline at shockwaveRadius around flash cell.
                let rInt = Int(shockwaveRadius.rounded())
                if rInt > 0 {
                    for dy in -rInt...rInt {
                        for dx in -rInt...rInt {
                            let dist = hypot(Float(dx), Float(dy))
                            guard dist <= Float(rInt), dist > Float(rInt - 1) else { continue }
                            let rx = cx + dx, ry = cy + dy
                            guard (0..<width).contains(rx), (0..<height).contains(ry) else { continue }
                            let rindex = ry * width + rx
                            pixels[rindex] = blendBlastFlash(onto: UInt32(littleEndian: pixels[rindex]), alpha: fade.alpha).littleEndian
                        }
                    }
                }
            }
        }

        return (pixels.withUnsafeBytes { Array($0) }, renderedChunks)
    }

    /// Rasterizes a single chunk into a 64x64 RGBA pixel buffer.
    /// Matches `rasterize` material coloring for the chunk's cells exactly.
    /// Pixels are ordered top-to-bottom (row 0 = top of chunk = localY 63),
    /// alpha=255 for every cell (background uses the dark cave color).
    /// Returns exactly 64*64*4 = 16384 bytes.
    public static func rasterizeChunk(
        chunk: ChunkSnapshot,
        frame: UInt64
    ) -> [UInt8] {
        let width = Simulation.chunkWidth
        let height = Simulation.chunkWidth
        let pixelCount = width * height

        // Start with background color (dark cave), fully opaque.
        var pixels = [UInt32](repeating: UInt32(0xff1f140f).littleEndian, count: pixelCount)

        let cx = chunk.position.x
        let cy = chunk.position.y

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
                let factor = min(max(ambient + Float(lightMap[channel]) / 255, 0), LightingPass.maxBrightness)
                basePixels[channel] = UInt8(min(255, (Float(basePixels[channel]) * factor).rounded(.toNearestOrEven)))
            }
            // alpha unchanged
        }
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

    /// Returns a brighter variant of the given 0xAABBGGRR color (used when attacking).
    /// Color format: byte 0 = R, byte 1 = G, byte 2 = B, byte 3 = A.
    public static func lighter(color: UInt32) -> UInt32 {
        let a = (color >> 24) & 0xff
        let r = min(255, Int(color & 0xff) + 40)
        let g = min(255, Int((color >> 8) & 0xff) + 40)
        let b = min(255, Int((color >> 16) & 0xff) + 40)
        return (a << 24) | (UInt32(b) << 16) | (UInt32(g) << 8) | UInt32(r)
    }

    
    
    /// Renders a single creature into the pixel buffer.
    /// Matches FixturePixels.rasterize creature rendering exactly.
    private static func renderCreature(
        _ creature: RenderCreature,
        into pixels: inout [UInt32],
        viewport: FixtureViewport,
        frame: UInt64,
        hazardMarks: inout [(index: Int, parity: Int)]
    ) {
        let width = viewport.columns
        let height = viewport.rows
        let species = species(for: creature.kind)
        
        // Compute screen position from creature position (lower-left)
        let cx = creature.position.x + species.width / 2 - viewport.center.x + width / 2
        let cy = height / 2 - 1 - creature.position.y + viewport.center.y
        
        let w = species.width
        let h = species.height
        let baseColor = FixturePixels.creatureColor(kind: creature.kind)
        let flashColor = FixturePixels.lighter(color: baseColor)
        
        for y in 0..<h {
            for x in 0..<w {
                let sx = cx + x - w / 2
                let sy = cy + y - h / 2
                guard (0..<width).contains(sx), (0..<height).contains(sy) else { continue }
                let pixelIndex = sy * width + sx
                let color = creature.hitFlashTicks > 0 ? flashColor : baseColor
                pixels[pixelIndex] = color.littleEndian
            }
        }
        
        // Hit flash hazard marks
        if creature.hitFlashTicks > 0 {
            for y in 0..<h {
                for x in 0..<w {
                    let sx = cx + x - w / 2
                    let sy = cy + y - h / 2
                    guard (0..<width).contains(sx), (0..<height).contains(sy) else { continue }
                    let pixelIndex = sy * width + sx
                    let parity = (sx + sy + Int(frame)) & 1
                    hazardMarks.append((pixelIndex, parity))
                }
            }
        }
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
        func luminance(_ base: UInt32) -> Double {
            func linear(_ component: UInt32) -> Double {
                let value = Double(component) / 255
                return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(base & 0xff)
                + 0.7152 * linear((base >> 8) & 0xff)
                + 0.0722 * linear((base >> 16) & 0xff)
        }
        var pixels = [UInt32](repeating: UInt32(0xff1f140f).littleEndian, count: width * height)
        var hazardMarks: [(index: Int, parity: Int)] = []
        var renderedChunks = 0
        let visibleChunks = viewport.visibleChunks
        let camX = Int(camera.position.x.rounded())
        let camY = Int(camera.position.y.rounded())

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
                    // Hazard marks (fire/lava/acid/burning pitch/oil) - character-based logic
                    // Character position (lower-left) derived from camera target center
                    let charWidth = FixtureCharacter.width
                    let charHeight = FixtureCharacter.height
                    let cameraTarget = CellPosition(
                        x: Int(renderFrame.camera.targetCenter.x.rounded()),
                        y: Int(renderFrame.camera.targetCenter.y.rounded())
                    )
                    let charX = cameraTarget.x - charWidth / 2
                    let charY = cameraTarget.y - charHeight / 2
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
        }

        // Draw character block (player) - matches old rasterize exactly
        // Character position = cameraTarget - (width/2, height/2)
        let cameraTarget = CellPosition(
            x: Int(renderFrame.camera.targetCenter.x.rounded()),
            y: Int(renderFrame.camera.targetCenter.y.rounded())
        )
        let charWidth = FixtureCharacter.width
        let charHeight = FixtureCharacter.height
        let charX = cameraTarget.x - charWidth / 2
        let charY = cameraTarget.y - charHeight / 2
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

        // Draw loot pickup glyphs on top of creatures - matches rasterize.
        drawPickups(renderFrame.pickups, into: &pixels, width: width, height: height, camX: camX, camY: camY)

        // Blast flash overlay (presentation only): age-based fade + shockwave
        // ring, alpha-composited over existing pixels on the CPU because Metal
        // does not alpha-blend. Composite alpha is a lit flag, 255 = lit by the
        // lighting pass, 0 = drawn unlit (used only by the exit band marker); no
        // other value may be written.
        // Excluded from the snapshot digest and save format.
        if let fade = blastFlashFade(frameTick: renderFrame.tick, flashTick: renderFrame.blastFlash.tick),
           !renderFrame.blastFlash.cells.isEmpty {
            let shockwaveRadius = Float(fade.age) * 8.0
            for cell in renderFrame.blastFlash.cells {
                let cx = cell.x - camX + width / 2
                let cy = height / 2 - 1 - cell.y + camY
                guard (0..<width).contains(cx), (0..<height).contains(cy) else { continue }
                let index = cy * width + cx
                pixels[index] = blendBlastFlash(onto: UInt32(littleEndian: pixels[index]), alpha: fade.alpha).littleEndian
                // Shockwave ring: outline at shockwaveRadius around flash cell.
                let rInt = Int(shockwaveRadius.rounded())
                if rInt > 0 {
                    for dy in -rInt...rInt {
                        for dx in -rInt...rInt {
                            let dist = hypot(Float(dx), Float(dy))
                            guard dist <= Float(rInt), dist > Float(rInt - 1) else { continue }
                            let rx = cx + dx, ry = cy + dy
                            guard (0..<width).contains(rx), (0..<height).contains(ry) else { continue }
                            let rindex = ry * width + rx
                            pixels[rindex] = blendBlastFlash(onto: UInt32(littleEndian: pixels[rindex]), alpha: fade.alpha).littleEndian
                        }
                    }
                }
            }
        }

        return (pixels.withUnsafeBytes { Array($0) }, renderedChunks)
    }
}
