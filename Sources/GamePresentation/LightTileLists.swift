import Foundation

/// Exact per-tile light lists shared by the CPU light map and the Metal
/// `lightingCompute` kernel.
///
/// The light map is cut into `tileSize` x `tileSize` texel tiles (the last
/// column and row may be partial). Tile `t` (row-major, `t = row * tileColumns
/// + column`) lists, in buffer order, every packed light whose clamped
/// outer-radius box (`texelBounds`) overlaps the tile. A light reaches a texel
/// only inside that box, so a consumer that walks just its tile's list and keeps
/// the per-texel distance test computes exactly what walking every light
/// would: culling changes no texel.
///
/// Memory: with `c_i` the tile columns and `r_i` the tile rows light `i`'s box
/// spans, the lists hold `E = sum(c_i * r_i)` entries, at most lights x tiles;
/// `offsets` adds `tileCount + 1` entries, all `UInt32`.
public struct LightTileLists: Equatable, Sendable {
    /// Tile edge in texels; the Metal kernel reads it as
    /// `NOIRPX_LIGHT_TILE_SIZE` and its threadgroups nest inside one tile.
    public static let tileSize = 16

    public let width: Int
    public let height: Int
    /// Length of the packed-light array the indices refer to.
    public let lightCount: Int
    /// `ceil(width / tileSize)`.
    public let tileColumns: Int
    /// `ceil(height / tileSize)`.
    public let tileRows: Int
    /// `tileCount + 1` prefix sums starting at 0: tile `t` lists
    /// `lightIndices[offsets[t]..<offsets[t + 1]]`.
    public let offsets: [UInt32]
    /// Packed-light indices, strictly increasing within each tile.
    public let lightIndices: [UInt32]

    public var tileCount: Int { tileColumns * tileRows }

    /// Lists, for every tile, each light whose `texelBounds` overlaps it. Serial
    /// and in buffer order, so the result depends only on the inputs.
    public init(lights: [GPULight], width: Int, height: Int) {
        precondition(width >= 0 && height >= 0)
        let tileColumns = Self.tiles(width)
        let tileRows = Self.tiles(height)
        let tileCount = tileColumns * tileRows
        // Tile t's count goes to starts[t + 1]; the running sum then turns the
        // counts into each tile's first entry.
        var starts = [Int](repeating: 0, count: tileCount + 1)
        for light in lights {
            guard let tiles = Self.tileRange(of: light, width: width, height: height) else { continue }
            for row in tiles.rows {
                for column in tiles.columns {
                    starts[row * tileColumns + column + 1] += 1
                }
            }
        }
        for tile in 0..<tileCount {
            starts[tile + 1] += starts[tile]
        }
        let total = starts[tileCount]
        Self.checkEntryCount(total)
        var cursors = starts
        let lightIndices = [UInt32](unsafeUninitializedCapacity: total) { buffer, initializedCount in
            for (index, light) in lights.enumerated() {
                guard let tiles = Self.tileRange(of: light, width: width, height: height) else { continue }
                for row in tiles.rows {
                    for column in tiles.columns {
                        let tile = row * tileColumns + column
                        buffer[cursors[tile]] = UInt32(index)
                        cursors[tile] += 1
                    }
                }
            }
            initializedCount = total
        }
        self.init(
            width: width,
            height: height,
            lightCount: lights.count,
            tileColumns: tileColumns,
            tileRows: tileRows,
            offsets: starts.map { UInt32($0) },
            lightIndices: lightIndices
        )
    }

    private init(
        width: Int,
        height: Int,
        lightCount: Int,
        tileColumns: Int,
        tileRows: Int,
        offsets: [UInt32],
        lightIndices: [UInt32]
    ) {
        self.width = width
        self.height = height
        self.lightCount = lightCount
        self.tileColumns = tileColumns
        self.tileRows = tileRows
        self.offsets = offsets
        self.lightIndices = lightIndices
    }

    /// Test and benchmark seam, not reachable from the app: every tile lists
    /// every light, which is the work of a kernel without tile lists.
    static func everyLightInEveryTile(lightCount: Int, width: Int, height: Int) -> LightTileLists {
        precondition(lightCount >= 0 && width >= 0 && height >= 0)
        let tileColumns = tiles(width)
        let tileRows = tiles(height)
        let tileCount = tileColumns * tileRows
        checkEntryCount(lightCount * tileCount)
        return LightTileLists(
            width: width,
            height: height,
            lightCount: lightCount,
            tileColumns: tileColumns,
            tileRows: tileRows,
            offsets: (0...tileCount).map { UInt32($0 * lightCount) },
            lightIndices: (0..<tileCount).flatMap { _ in (0..<lightCount).map { UInt32($0) } }
        )
    }

    /// Inclusive texel box a light can reach, clamped to the grid.
    struct TexelBounds: Equatable {
        let minX: Int
        let maxX: Int
        let minY: Int
        let maxY: Int
    }

    /// The light's outer-radius box `floor(p - 2r)...ceil(p + 2r)` clamped to
    /// the grid, or nil when it lies entirely off the grid. The single
    /// definition of a light's reach for the tile builder and the CPU light map.
    static func texelBounds(of light: GPULight, width: Int, height: Int) -> TexelBounds? {
        let lightX = light.positionRadius.x
        let lightY = light.positionRadius.y
        let outerRadius = light.positionRadius.z * 2
        let minX = max(0, Int((lightX - outerRadius).rounded(.down)))
        let maxX = min(width - 1, Int((lightX + outerRadius).rounded(.up)))
        let minY = max(0, Int((lightY - outerRadius).rounded(.down)))
        let maxY = min(height - 1, Int((lightY + outerRadius).rounded(.up)))
        guard minX <= maxX, minY <= maxY else { return nil }
        return TexelBounds(minX: minX, maxX: maxX, minY: minY, maxY: maxY)
    }

    /// The light indices listed for one tile.
    func lightIndices(inTileAtColumn column: Int, row: Int) -> ArraySlice<UInt32> {
        precondition((0..<tileColumns).contains(column) && (0..<tileRows).contains(row))
        let tile = row * tileColumns + column
        return lightIndices[Int(offsets[tile])..<Int(offsets[tile + 1])]
    }

    private static func tiles(_ texels: Int) -> Int {
        (texels + tileSize - 1) / tileSize
    }

    private static func tileRange(
        of light: GPULight,
        width: Int,
        height: Int
    ) -> (columns: ClosedRange<Int>, rows: ClosedRange<Int>)? {
        guard let bounds = texelBounds(of: light, width: width, height: height) else { return nil }
        return (bounds.minX / tileSize...bounds.maxX / tileSize, bounds.minY / tileSize...bounds.maxY / tileSize)
    }

    private static func checkEntryCount(_ total: Int) {
        // Offsets are UInt32. Entries <= lights x tiles, and tiles <= 27 x 27 =
        // 729 for a 427-cell long edge, so this cannot fail below about 5.89 M
        // lights. The visible region holds at most 8 x 8 chunks, 262,144 cells,
        // so it cannot hold that many emissive cells. It fails fast by
        // design: the CPU fallback could not light such a frame either, and
        // dropping lights would break exactness.
        precondition(total <= Int(UInt32.max), "light tile entries exceed UInt32")
    }
}
