import SimulationCore

/// The texture motif of one biome's underground background.
public enum BackgroundMotif: CaseIterable, Sendable {
    /// Wavy rock layers with moss flecks (Mossy Surface).
    case strata
    /// Rock behind a grid of timber posts and beams (Collapsed Mine).
    case timbering
    /// Grey rock under soot blotches and drip streaks (Coal Works).
    case soot
    /// Wet stone crossed by wavering ripple lines (Flooded Galleries).
    case ripples
    /// Icy stone with diagonal frost needles and glints (Frozen Vault).
    case frost
    /// Dusky rock scattered with round spore clusters (Fungal Hollow).
    case spores
    /// Scorched rock split by ember cracks and sparks (Ember Shafts).
    case embers
    /// Flat-shaded crystal facets with bright edges (Crystal Lab).
    case facets
}

/// Colours and motif of one biome's background. Both colours are dark so
/// the lit composite keeps every material brighter than the background.
public struct BackgroundStyle: Equatable, Sendable {
    /// Rock colour, RGB.
    public let base: SIMD3<UInt8>
    /// Motif colour, RGB.
    public let accent: SIMD3<UInt8>
    public let motif: BackgroundMotif

    public init(base: SIMD3<UInt8>, accent: SIMD3<UInt8>, motif: BackgroundMotif) {
        self.base = base
        self.accent = accent
        self.motif = motif
    }
}

/// The world-locked underground background behind empty cells.
///
/// Each biome has one 128 x 128 tile that repeats over the world: world cell
/// (x, y) shows texel (x mod 128, y mod 128). Tiles are built once, on first
/// use, from integer hashes and integer motif formulas, so every platform and
/// render path gives the same colour for a cell. Colours are RGBA bytes,
/// packed like the legacy background `UInt32(0xff1f140f).littleEndian`.
public enum BackgroundPattern {
    public static let tileSize = 128

    /// Style index of a band whose biome has no style: the legacy colour.
    public static let legacyStyleIndex: UInt8 = 255

    /// The legacy background colour, shown where no biome is known.
    public static let legacyColor = UInt32(0xff1f140f).littleEndian

    /// Roster biome names in roster order; index = style index.
    public static let biomeNames: [String] = (0..<CaveBiomeRoster.allSpecsCount).map {
        CaveBiomeRoster.biomeName(forLevel: $0 + 1)
    }

    /// One style per roster biome, in roster order.
    public static let styles: [BackgroundStyle] = {
        precondition(Set(styleTable.keys) == Set(biomeNames) && biomeNames.count == styleTable.count,
                     "Every roster biome needs exactly one background style")
        precondition(biomeNames.count < Int(legacyStyleIndex), "Style indices must stay below the legacy index")
        return biomeNames.map { name in
            guard let style = styleTable[name] else { preconditionFailure("No background style for \(name)") }
            return style
        }
    }()

    /// Each biome's style; tinted by the biome's ambient colour.
    private static let styleTable: [String: BackgroundStyle] = [
        "Mossy Surface": BackgroundStyle(base: SIMD3(34, 40, 28), accent: SIMD3(52, 64, 36), motif: .strata),
        "Collapsed Mine": BackgroundStyle(base: SIMD3(42, 36, 30), accent: SIMD3(68, 50, 32), motif: .timbering),
        "Coal Works": BackgroundStyle(base: SIMD3(34, 34, 36), accent: SIMD3(18, 18, 20), motif: .soot),
        "Flooded Galleries": BackgroundStyle(base: SIMD3(22, 32, 46), accent: SIMD3(40, 58, 78), motif: .ripples),
        "Frozen Vault": BackgroundStyle(base: SIMD3(30, 41, 57), accent: SIMD3(72, 94, 116), motif: .frost),
        "Fungal Hollow": BackgroundStyle(base: SIMD3(36, 26, 40), accent: SIMD3(78, 54, 84), motif: .spores),
        "Ember Shafts": BackgroundStyle(base: SIMD3(44, 26, 18), accent: SIMD3(116, 54, 20), motif: .embers),
        "Crystal Lab": BackgroundStyle(base: SIMD3(34, 30, 54), accent: SIMD3(66, 58, 100), motif: .facets),
    ]

    private static let styleIndexByBiome: [String: UInt8] = Dictionary(
        uniqueKeysWithValues: biomeNames.enumerated().map { ($0.element, UInt8($0.offset)) })

    /// The style of a roster biome; exact, case-sensitive name match. Nil for
    /// any other name ("surface", "sanctuary", "", unknown).
    public static func styleIndex(forBiome name: String) -> UInt8? {
        styleIndexByBiome[name]
    }

    /// The background colour of world cell (`worldX`, `worldY`) in `style`;
    /// `legacyStyleIndex` gives the legacy colour.
    public static func color(worldX: Int, worldY: Int, style: UInt8) -> UInt32 {
        if style == legacyStyleIndex { return legacyColor }
        precondition(Int(style) < styles.count, "Unknown background style \(style)")
        let offset = texelOffset(style: Int(style), tileX: wrap(worldX), tileY: wrap(worldY))
        let r = UInt32(tiles[offset])
        let g = UInt32(tiles[offset + 1])
        let b = UInt32(tiles[offset + 2])
        let a = UInt32(tiles[offset + 3])
        return (r | g << 8 | b << 16 | a << 24).littleEndian
    }

    /// Fills `pixels` (`width` x `height` RGBA, row 0 = top) with the
    /// background: pixel (col, row) shows world cell (originX + col, topY - row).
    public static func fill(_ pixels: inout [UInt8], width: Int, height: Int, originX: Int, topY: Int,
                            source: BackgroundBiomeSource) {
        precondition(width >= 0 && height >= 0 && pixels.count >= width * height * 4, "pixel buffer too small")
        guard width > 0, height > 0 else { return }
        switch source {
        case .none:
            fillLegacy(&pixels, count: width * height)
        case .uniform(let style):
            if style == legacyStyleIndex {
                fillLegacy(&pixels, count: width * height)
                return
            }
            precondition(Int(style) < styles.count, "Unknown background style \(style)")
            tiles.withUnsafeBytes { tileBytes in
                pixels.withUnsafeMutableBytes { pixelBytes in
                    for row in 0..<height {
                        copySpan(from: tileBytes, to: pixelBytes, style: Int(style), worldX: originX,
                                 tileY: wrap(topY - row), count: width, destination: row * width * 4)
                    }
                }
            }
        case .columns(let columns):
            tiles.withUnsafeBytes { tileBytes in
                pixels.withUnsafeMutableBytes { pixelBytes in
                    var rowStyles = BackgroundBiomeColumns.RowStyles(columns, originX: originX, width: width,
                                                                     topDepth: -1 - topY)
                    for row in 0..<height {
                        let worldY = topY - row
                        let tileY = wrap(worldY)
                        rowStyles.advance(toDepth: -1 - worldY)
                        let columnStyles = rowStyles.styles
                        // Runs of one style copy like `.uniform`.
                        var column = 0
                        var style = columnStyles[0]
                        while column < width {
                            var runEnd = column + 1
                            var nextStyle = style
                            while runEnd < width {
                                nextStyle = columnStyles[runEnd]
                                if nextStyle != style { break }
                                runEnd += 1
                            }
                            let destination = (row * width + column) * 4
                            if style == legacyStyleIndex {
                                for pixel in 0..<(runEnd - column) {
                                    pixelBytes.storeBytes(of: legacyColor, toByteOffset: destination + pixel * 4,
                                                          as: UInt32.self)
                                }
                            } else {
                                precondition(Int(style) < styles.count, "Unknown background style \(style)")
                                copySpan(from: tileBytes, to: pixelBytes, style: Int(style),
                                         worldX: originX + column, tileY: tileY, count: runEnd - column,
                                         destination: destination)
                            }
                            column = runEnd
                            style = nextStyle
                        }
                    }
                }
            }
        }
    }

    // MARK: - Tile access

    /// Copies `count` texels of tile row `tileY`, starting at world column
    /// `worldX`, to `destination`: one memcpy per tile-row segment.
    private static func copySpan(from tileBytes: UnsafeRawBufferPointer, to pixelBytes: UnsafeMutableRawBufferPointer,
                                 style: Int, worldX: Int, tileY: Int, count: Int, destination: Int) {
        var remaining = count
        var tileX = wrap(worldX)
        var target = destination
        while remaining > 0 {
            let segment = min(remaining, tileSize - tileX)
            let source = texelOffset(style: style, tileX: tileX, tileY: tileY)
            (pixelBytes.baseAddress! + target).copyMemory(from: tileBytes.baseAddress! + source, byteCount: segment * 4)
            remaining -= segment
            target += segment * 4
            tileX = 0
        }
    }

    private static func fillLegacy(_ pixels: inout [UInt8], count: Int) {
        pixels.withUnsafeMutableBytes { pixelBytes in
            for index in 0..<count {
                pixelBytes.storeBytes(of: legacyColor, toByteOffset: index * 4, as: UInt32.self)
            }
        }
    }

    @inline(__always)
    private static func wrap(_ value: Int) -> Int { value & (tileSize - 1) }

    @inline(__always)
    private static func texelOffset(style: Int, tileX: Int, tileY: Int) -> Int {
        ((style * tileSize + tileY) * tileSize + tileX) * 4
    }

    /// Every style's tile, RGBA, indexed by `texelOffset`; built once on first
    /// use (a static let initializes exactly once, thread-safe).
    private static let tiles: [UInt8] = {
        var bytes = [UInt8](repeating: 0, count: styles.count * tileSize * tileSize * 4)
        for (index, style) in styles.enumerated() {
            for tileY in 0..<tileSize {
                for tileX in 0..<tileSize {
                    let rgb = texel(style: style, salt: UInt64(index + 1), x: tileX, y: tileY)
                    let offset = texelOffset(style: index, tileX: tileX, tileY: tileY)
                    bytes[offset] = rgb.r
                    bytes[offset + 1] = rgb.g
                    bytes[offset + 2] = rgb.b
                    bytes[offset + 3] = 255
                }
            }
        }
        return bytes
    }()

    // MARK: - Tile generation (integer only)

    /// One texel: `mix` (0...256) blends base toward accent, `shade` adds a
    /// small signed brightness offset.
    private static func texel(style: BackgroundStyle, salt: UInt64, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8) {
        let (mix, shade) = motifValue(style.motif, salt: salt, x: x, y: y)
        func channel(_ base: UInt8, _ accent: UInt8) -> UInt8 {
            let value = Int(base) + (Int(accent) - Int(base)) * mix / 256 + shade
            return UInt8(clamping: value)
        }
        return (channel(style.base.x, style.accent.x), channel(style.base.y, style.accent.y),
                channel(style.base.z, style.accent.z))
    }

    /// Motif formulas on tile coordinates 0..<128. Every term repeats with a
    /// period dividing 128, so tiles join without seams.
    private static func motifValue(_ motif: BackgroundMotif, salt: UInt64, x: Int, y: Int) -> (mix: Int, shade: Int) {
        let grain = Int(hash(x, y, salt) & 0xff)
        let grit = (grain - 128) >> 4
        switch motif {
        case .strata:
            // Layers bend with x and wobble a little with y; moss clings in patches.
            let warp = (noise(x, 0, shift: 5, salt: salt &+ 10) >> 3) + (noise(x, y, shift: 4, salt: salt &+ 13) >> 6)
            let layer = wrap(y + warp) >> 3
            let tone = Int(hash(layer, 0, salt &+ 11) & 0xff)
            let edge = wrap(y + warp) & 7 == 0 ? -4 : 0
            let moss = grain < 64 && layered(x, y, salt: salt &+ 12) > 145 ? 230 : 0
            return (max(tone * 3 / 4, moss), grit + edge)
        case .timbering:
            let postX = x & 63
            let beamY = y & 63
            let rock = noise(x, y, shift: 4, salt: salt &+ 10) / 4
            if beamY < 6 {
                let grainLine = Int(hash(0, y, salt &+ 11) & 0x3f)
                let edge = beamY == 0 || beamY == 5 ? -6 : 0
                return (180 + grainLine / 2, grit / 2 + edge)
            }
            if (24..<30).contains(postX) {
                let grainLine = Int(hash(x, 0, salt &+ 12) & 0x3f)
                let edge = postX == 24 || postX == 29 ? -6 : 0
                return (160 + grainLine / 2, grit / 2 + edge)
            }
            return (rock, grit)
        case .soot:
            let blotch = layered(x, y, salt: salt &+ 10)
            let soot = blotch > 140 ? min(256, (blotch - 140) * 3) : 0
            // Drips run down from a hashed start in one column pair of five.
            let pair = x >> 1
            let dripLength = 16 + Int(hash(pair, 0, salt &+ 11) % 48)
            let along = wrap(Int(hash(pair, 1, salt &+ 12) & 0x7f) - y)
            let drip = hash(pair, 2, salt &+ 13) % 5 == 0 && along < dripLength
                ? 220 - along * 160 / dripLength : 0
            let glint = grain > 250 ? 12 : 0
            return (max(soot, drip), grit + glint)
        case .ripples:
            let wave = triangle(x + (noise(x, y, shift: 5, salt: salt &+ 10) >> 3), period: 64) >> 2
            let line = (y + wave) & 15
            let crest = line == 0 ? 220 : line == 1 ? 120 : 0
            let caustic = noise(x, y, shift: 3, salt: salt &+ 11) / 5
            return (max(crest, caustic), grit)
        case .frost:
            let field = noise(x, y, shift: 5, salt: salt &+ 10)
            let needle = ((x + y) & 31 == 0 || (x - y) & 31 == 0) && field > 110 ? 200 : 0
            let rime = layered(x, y, salt: salt &+ 11) / 4
            let glint = grain > 248 ? 40 : 0
            return (max(needle, rime), grit + glint)
        case .spores:
            let cellX = x >> 4
            let cellY = y >> 4
            let seed = hash(cellX, cellY, salt &+ 10)
            let centerX = (cellX << 4) + 5 + Int(seed % 6)
            let centerY = (cellY << 4) + 5 + Int((seed >> 4) % 6)
            let radius = 2 + Int((seed >> 8) & 3)
            let dx = x - centerX
            let dy = y - centerY
            let distance = dx * dx + dy * dy
            let spot = (seed >> 12) & 3 != 0 && distance <= radius * radius
                ? 256 - distance * 160 / (radius * radius + 1) : 0
            let dust = noise(x, y, shift: 4, salt: salt &+ 11) / 5
            return (max(spot, dust), grit)
        case .embers:
            // Cracks follow the mid contour of layered noise, with a faint glow.
            let offset = abs(layered(x, y, salt: salt &+ 10) - 128)
            let crack = offset < 6 ? 240 - offset * 24 : offset < 16 ? (16 - offset) * 6 : 0
            let ash = layered(x, y, salt: salt &+ 11) / 6
            let spark = grain > 251 ? 220 : 0
            return (max(crack, ash, spark), grit)
        case .facets:
            let (nearest, secondDistance, nearestDistance) = facet(x, y, salt: salt &+ 10)
            let tone = Int(hash(nearest.x, nearest.y, salt &+ 11) & 0xff) * 5 / 8
            let isEdge = secondDistance - nearestDistance < 40
            return (isEdge ? 230 : tone, grit / 2)
        }
    }

    /// The nearest facet point of (x, y) on a wrapping 4 x 4 lattice of
    /// 32-cell cells, and the squared distances to the two nearest points.
    private static func facet(_ x: Int, _ y: Int, salt: UInt64)
        -> (nearest: (x: Int, y: Int), secondDistance: Int, nearestDistance: Int) {
        let cellX = x >> 5
        let cellY = y >> 5
        var nearest = (x: 0, y: 0)
        var best = Int.max
        var second = Int.max
        for offsetY in -1...1 {
            for offsetX in -1...1 {
                let latticeX = cellX + offsetX
                let latticeY = cellY + offsetY
                let seed = hash(latticeX & 3, latticeY & 3, salt)
                let pointX = (latticeX << 5) + 4 + Int(seed % 24)
                let pointY = (latticeY << 5) + 4 + Int((seed >> 8) % 24)
                let distance = (x - pointX) * (x - pointX) + (y - pointY) * (y - pointY)
                if distance < best {
                    second = best
                    best = distance
                    nearest = (latticeX & 3, latticeY & 3)
                } else if distance < second {
                    second = distance
                }
            }
        }
        return (nearest, second, best)
    }

    /// Three octaves of `noise` (spacings 32, 16, 8; weights 2:1:1), 0...255:
    /// rounder shapes than one lattice.
    private static func layered(_ x: Int, _ y: Int, salt: UInt64) -> Int {
        (noise(x, y, shift: 5, salt: salt) * 2 + noise(x, y, shift: 4, salt: salt &+ 100)
            + noise(x, y, shift: 3, salt: salt &+ 200)) / 4
    }

    /// Triangle wave 0...period/2 with the given period (a power of two).
    private static func triangle(_ value: Int, period: Int) -> Int {
        abs((value & (period - 1)) - period / 2)
    }

    /// Periodic value noise 0...255 on a lattice of spacing `1 << shift`,
    /// wrapping every 128 cells, with an integer smoothstep.
    private static func noise(_ x: Int, _ y: Int, shift: Int, salt: UInt64) -> Int {
        let spacing = 1 << shift
        let cells = tileSize >> shift
        let latticeX = wrap(x) >> shift
        let latticeY = wrap(y) >> shift
        let nextX = (latticeX + 1) & (cells - 1)
        let nextY = (latticeY + 1) & (cells - 1)
        let fractionX = smoothstep((x & (spacing - 1)) * 256 / spacing)
        let fractionY = smoothstep((y & (spacing - 1)) * 256 / spacing)
        func corner(_ cornerX: Int, _ cornerY: Int) -> Int { Int(hash(cornerX, cornerY, salt) & 0xff) }
        let top = corner(latticeX, latticeY) * 256 + (corner(nextX, latticeY) - corner(latticeX, latticeY)) * fractionX
        let bottom = corner(latticeX, nextY) * 256 + (corner(nextX, nextY) - corner(latticeX, nextY)) * fractionX
        return (top * 256 + (bottom - top) * fractionY) >> 16
    }

    /// 3f^2 - 2f^3 on fixed-point 0...256.
    private static func smoothstep(_ fraction: Int) -> Int {
        (fraction * fraction * (768 - 2 * fraction)) >> 16
    }

    /// Fixed-constant xorshift-multiply mix of a lattice point and salt.
    private static func hash(_ x: Int, _ y: Int, _ salt: UInt64) -> UInt64 {
        var value = UInt64(truncatingIfNeeded: x) &* 0x9E37_79B9_7F4A_7C15
        value ^= UInt64(truncatingIfNeeded: y) &* 0xC2B2_AE3D_27D4_EB4F
        value ^= salt &* 0x1656_67B1_9E37_79F9
        value ^= value >> 33
        value &*= 0xFF51_AFD7_ED55_8CCD
        value ^= value >> 33
        value &*= 0xC4CE_B9FE_1A85_EC53
        value ^= value >> 33
        return value
    }
}

/// Which background style each pixel shows.
public enum BackgroundBiomeSource: Equatable, Sendable {
    /// No biome: the legacy colour.
    case none
    /// One style everywhere.
    case uniform(style: UInt8)
    /// A style per world column and depth (streamed run bands).
    case columns(BackgroundBiomeColumns)

    /// A Cave Run level's biome: its style, or `.none` for a name without
    /// one ("surface", "sanctuary", unknown).
    public static func cave(_ biomeName: String) -> Self {
        guard let style = BackgroundPattern.styleIndex(forBiome: biomeName) else { return .none }
        return .uniform(style: style)
    }

    /// The streamed world's depth bands over the resident chunks' cell span:
    /// `.none` without resident chunks, `.uniform` when the span lies inside
    /// one band, `.columns` otherwise.
    public static func streamed(generator: StreamedWorldGenerator, residentChunks: Set<ChunkPosition>) -> Self {
        guard let first = residentChunks.first else { return .none }
        let chunkSize = Simulation.chunkWidth
        var minChunkX = first.x
        var maxChunkX = first.x
        var minChunkY = first.y
        var maxChunkY = first.y
        for chunk in residentChunks {
            minChunkX = min(minChunkX, chunk.x)
            maxChunkX = max(maxChunkX, chunk.x)
            minChunkY = min(minChunkY, chunk.y)
            maxChunkY = max(maxChunkY, chunk.y)
        }
        let minX = minChunkX * chunkSize
        let width = (maxChunkX - minChunkX + 1) * chunkSize
        let minDepth = -1 - (maxChunkY * chunkSize + chunkSize - 1)
        let maxDepth = -1 - minChunkY * chunkSize
        let bandCount = StreamedWorldGenerator.bandCount
        var firstBand = [UInt8](repeating: 0, count: width)
        var boundaryOffsets = [Int32](repeating: 0, count: width + 1)
        var boundaries: [Int32] = []
        for column in 0..<width {
            let x = minX + column
            var band = 0
            for k in 1..<bandCount {
                let boundary = generator.bandBoundaryDepth(k, atX: x)
                if minDepth >= boundary {
                    band += 1
                } else if boundary <= maxDepth {
                    boundaries.append(Int32(boundary))
                }
            }
            firstBand[column] = UInt8(band)
            boundaryOffsets[column + 1] = Int32(boundaries.count)
        }
        let bandStyle = StreamedWorldGenerator.bandNames.map {
            BackgroundPattern.styleIndex(forBiome: $0) ?? BackgroundPattern.legacyStyleIndex
        }
        if boundaries.isEmpty, firstBand.allSatisfy({ $0 == firstBand[0] }) {
            let style = bandStyle[Int(firstBand[0])]
            return style == BackgroundPattern.legacyStyleIndex ? .none : .uniform(style: style)
        }
        return .columns(BackgroundBiomeColumns(minX: minX, minDepth: minDepth, maxDepth: maxDepth,
                                               firstBand: firstBand, boundaryOffsets: boundaryOffsets,
                                               boundaries: boundaries, bandStyle: bandStyle))
    }
}

/// Band per world column over a depth span, as the streamed generator lays
/// it out: a cell at depth d in column x lies in the band after every
/// boundary at or above d (`d >= boundary`, the generator's rule).
///
/// Outside the span the lookup clamps: a column left or right of it uses the
/// nearest edge column; a depth above `minDepth` uses `firstBand`, one below
/// `maxDepth` the band after the column's last boundary. Clamped pixels show
/// non-resident cells, so the clamp never meets real terrain. Band edges are
/// hard.
public struct BackgroundBiomeColumns: Equatable, Sendable {
    /// World x of column 0.
    public let minX: Int
    /// Shallowest and deepest depth of the span (depth = -1 - y).
    public let minDepth: Int
    public let maxDepth: Int
    /// Band at `minDepth`, per column.
    public let firstBand: [UInt8]
    /// Column c's boundaries are `boundaries[boundaryOffsets[c]..<boundaryOffsets[c + 1]]`.
    public let boundaryOffsets: [Int32]
    /// Band boundary depths in (minDepth, maxDepth], ascending per column.
    public let boundaries: [Int32]
    /// Style index per band; `BackgroundPattern.legacyStyleIndex` for a band
    /// whose name has no style.
    public let bandStyle: [UInt8]

    public init(minX: Int, minDepth: Int, maxDepth: Int, firstBand: [UInt8], boundaryOffsets: [Int32],
                boundaries: [Int32], bandStyle: [UInt8]) {
        precondition(!firstBand.isEmpty && boundaryOffsets.count == firstBand.count + 1, "column arrays disagree")
        precondition(boundaryOffsets.first == 0 && boundaryOffsets.last.map(Int.init) == boundaries.count,
                     "boundary offsets must span the boundaries")
        precondition(minDepth <= maxDepth, "empty depth span")
        self.minX = minX
        self.minDepth = minDepth
        self.maxDepth = maxDepth
        self.firstBand = firstBand
        self.boundaryOffsets = boundaryOffsets
        self.boundaries = boundaries
        self.bandStyle = bandStyle
    }

    /// The style of the cell at column `x` and `depth`, clamped as the type
    /// describes.
    public func style(atX x: Int, depth: Int) -> UInt8 {
        let column = min(max(x - minX, 0), firstBand.count - 1)
        var band = Int(firstBand[column])
        for index in Int(boundaryOffsets[column])..<Int(boundaryOffsets[column + 1])
            where depth >= Int(boundaries[index]) {
            band += 1
        }
        return bandStyle[band]
    }
    /// The `style(atX:depth:)` of `width` consecutive columns from `originX`,
    /// kept current as the depth grows one row at a time: each column
    /// remembers its band and the next boundary, so a row costs one compare
    /// per column instead of a walk over the column's boundaries.
    struct RowStyles {
        private let columns: BackgroundBiomeColumns
        private var band: [Int]
        private var nextIndex: [Int]
        private var endIndex: [Int]
        private var nextBoundary: [Int]
        private(set) var styles: [UInt8]

        init(_ columns: BackgroundBiomeColumns, originX: Int, width: Int, topDepth: Int) {
            self.columns = columns
            band = [Int](repeating: 0, count: width)
            nextIndex = [Int](repeating: 0, count: width)
            endIndex = [Int](repeating: 0, count: width)
            nextBoundary = [Int](repeating: Int.max, count: width)
            styles = [UInt8](repeating: 0, count: width)
            for index in 0..<width {
                let column = min(max(originX + index - columns.minX, 0), columns.firstBand.count - 1)
                band[index] = Int(columns.firstBand[column])
                nextIndex[index] = Int(columns.boundaryOffsets[column])
                endIndex[index] = Int(columns.boundaryOffsets[column + 1])
                loadNextBoundary(index)
            }
            advance(toDepth: topDepth)
        }

        /// Moves every column to `depth`, which never decreases between calls.
        mutating func advance(toDepth depth: Int) {
            for index in 0..<band.count {
                while depth >= nextBoundary[index] {
                    band[index] += 1
                    nextIndex[index] += 1
                    loadNextBoundary(index)
                }
                styles[index] = columns.bandStyle[band[index]]
            }
        }

        private mutating func loadNextBoundary(_ index: Int) {
            nextBoundary[index] = nextIndex[index] < endIndex[index]
                ? Int(columns.boundaries[nextIndex[index]]) : Int.max
        }
    }
}
