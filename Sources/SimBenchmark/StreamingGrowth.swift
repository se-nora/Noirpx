/// Acting-cell growth per depth band on the `--streaming` path: for each tick
/// whose simulated region lies wholly inside one band's nominal depth
/// (`StreamedWorldGenerator.nominalDepths(band:)`), the live acting cells of
/// the region beside the acting cells the generator put into its resident
/// chunks. A band's ratio is its live peak over its generated peak across
/// those ticks, and its factor that ratio rounded up: the reaction growth the
/// content budget charges the band.
///
/// Both counts cover one region: `StreamedWorld.simulatedRegion` read after
/// `advance(focus:)` returns. Chunks that step installed into it have not been
/// ticked yet, so they count as generated in both. A band without sample
/// ticks or with no generated acting cell is unmeasured and fails the run.
///
/// It reads only public world and generator state and never mutates either.
/// Each chunk's generated count is computed once.

import Foundation
import SimulationCore

struct StreamingGrowth {
    /// One depth band's samples.
    struct Band: Equatable {
        let band: Int
        var sampleTicks = 0
        var generatedPeak = 0
        var livePeak = 0

        var isMeasured: Bool { sampleTicks > 0 && generatedPeak > 0 }

        /// `livePeak / generatedPeak` rounded up; nil when unmeasured.
        var factor: Int? {
            isMeasured ? (livePeak + generatedPeak - 1) / generatedPeak : nil
        }

        /// The ratio in thousandths, rounded up; nil when unmeasured.
        var ratioThousandths: Int? {
            isMeasured ? (livePeak * 1_000 + generatedPeak - 1) / generatedPeak : nil
        }

        var line: String {
            let ratio = ratioThousandths.map { "\($0 / 1_000)." + String(format: "%03d", $0 % 1_000) } ?? "none"
            return "STREAMING_GROWTH BAND=\(band) SAMPLE_TICKS=\(sampleTicks) GENERATED_PEAK=\(generatedPeak) " +
                "LIVE_PEAK=\(livePeak) RATIO=\(ratio) FACTOR=\(factor.map(String.init) ?? "none")"
        }
    }

    /// The first tick with the greatest live acting count of the whole path.
    struct Peak: Equatable {
        let tick: Int
        let focus: CellPosition
        /// The band whose nominal depth holds the region; nil across a band
        /// boundary or the border.
        let band: Int?
        /// Cell depths of the region, shallowest to deepest.
        let depths: ClosedRange<Int>
        let live: Int
        let generated: Int

        var line: String {
            "STREAMING_GROWTH_PEAK TICK=\(tick) FOCUS=\(focus.x),\(focus.y) " +
                "BAND=\(band.map(String.init) ?? "none") DEPTHS=\(depths.lowerBound)...\(depths.upperBound) " +
                "LIVE=\(live) GENERATED=\(generated)"
        }
    }

    struct Report: Equatable {
        var bands: [Band] = []
        var peak: Peak?

        /// Every band present in order and measured.
        var isComplete: Bool {
            bands.count == StreamedWorldGenerator.bandCount
                && bands.enumerated().allSatisfy { index, band in band.band == index && band.isMeasured }
        }

        /// One line per band in band order (a missing band prints as
        /// unmeasured), then the peak line.
        var lines: [String] {
            var lines = (0..<StreamedWorldGenerator.bandCount).map { index in
                (bands.first { $0.band == index } ?? Band(band: index)).line
            }
            lines.append(peak?.line ?? "STREAMING_GROWTH_PEAK none")
            return lines
        }
    }

    let generator: StreamedWorldGenerator
    private var bands = (0..<StreamedWorldGenerator.bandCount).map { Band(band: $0) }
    private var peak: Peak?
    private var generatedPerChunk: [ChunkPosition: Int] = [:]

    init(generator: StreamedWorldGenerator) {
        self.generator = generator
    }

    /// Chunks whose generated acting count has been computed.
    var computedChunkCount: Int { generatedPerChunk.count }

    var report: Report { Report(bands: bands, peak: peak) }

    /// Cell depths of `region`, shallowest to deepest.
    static func depths(of region: ChunkRegion) -> ClosedRange<Int> {
        let width = Simulation.chunkWidth
        return (-1 - (region.y.upperBound * width + width - 1))...(-1 - region.y.lowerBound * width)
    }

    /// The band whose nominal depth holds every row of `region`, else nil.
    static func band(of region: ChunkRegion) -> Int? {
        let depths = depths(of: region)
        return (0..<StreamedWorldGenerator.bandCount).first { band in
            let nominal = StreamedWorldGenerator.nominalDepths(band: band)
            return nominal.contains(depths.lowerBound) && nominal.contains(depths.upperBound)
        }
    }

    /// Generated acting cells of the resident chunks of `region`.
    mutating func generatedActingCells(in region: ChunkRegion, isResident: (ChunkPosition) -> Bool) -> Int {
        var count = 0
        for y in region.y {
            for x in region.x {
                let position = ChunkPosition(x: x, y: y)
                guard isResident(position) else { continue }
                count += generatedActingCells(of: position)
            }
        }
        return count
    }

    /// Records tick `tick`: `live` acting cells in `region`. A nil region
    /// (no step yet) records nothing.
    mutating func sample(tick: Int, focus: CellPosition, region: ChunkRegion?, live: Int,
                         isResident: (ChunkPosition) -> Bool) {
        guard let region else { return }
        let band = Self.band(of: region)
        let isNewPeak = peak.map { live > $0.live } ?? true
        guard band != nil || isNewPeak else { return }
        let generated = generatedActingCells(in: region, isResident: isResident)
        if isNewPeak {
            peak = Peak(tick: tick, focus: focus, band: band, depths: Self.depths(of: region), live: live,
                        generated: generated)
        }
        if let band {
            bands[band].sampleTicks += 1
            bands[band].generatedPeak = max(bands[band].generatedPeak, generated)
            bands[band].livePeak = max(bands[band].livePeak, live)
        }
    }

    private mutating func generatedActingCells(of position: ChunkPosition) -> Int {
        if let count = generatedPerChunk[position] { return count }
        let width = Simulation.chunkWidth
        let count = generator.actingCellCount(in: CellRect(minX: position.x * width, minY: position.y * width,
                                                           maxX: position.x * width + width - 1,
                                                           maxY: position.y * width + width - 1))
        generatedPerChunk[position] = count
        return count
    }
}
