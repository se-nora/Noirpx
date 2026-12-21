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
/// A band's dwell (`Dwell`) holds the focus still for
/// `StreamingBenchmark.dwellTicks` ticks on a world of its own and compares
/// the region's live peak with the acting cells the generator put into it: the
/// growth a camera that stays put sees. A dwell
/// outside its band's nominal depth, shorter than
/// `StreamingBenchmark.minimumDwellTicks` or with no generated acting cell is
/// unmeasured and fails the run.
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
            isMeasured ? StreamingGrowth.factor(live: livePeak, generated: generatedPeak) : nil
        }

        /// The ratio in thousandths, rounded up; nil when unmeasured.
        var ratioThousandths: Int? {
            isMeasured ? StreamingGrowth.ratioThousandths(live: livePeak, generated: generatedPeak) : nil
        }

        var line: String {
            "STREAMING_GROWTH BAND=\(band) SAMPLE_TICKS=\(sampleTicks) GENERATED_PEAK=\(generatedPeak) " +
                "LIVE_PEAK=\(livePeak) RATIO=\(StreamingGrowth.ratioText(ratioThousandths)) " +
                "FACTOR=\(factor.map(String.init) ?? "none")"
        }
    }

    /// One band's stationary dwell: the focus held at `focus` for
    /// `dwellTicks` ticks, the live acting cells of the simulated region read
    /// after each tick beside the acting cells the generator put into its
    /// resident chunks before the first.
    struct Dwell: Equatable {
        let band: Int
        let focus: CellPosition
        /// Every tick simulated one full 9 × 9-chunk region wholly inside
        /// the band's nominal depth (`dwellRegionIsInBand`).
        var inBand: Bool
        var dwellTicks: Int
        var generated: Int
        var livePeak: Int
        var liveEnd: Int
        /// Zero-based index of the first tick that reached `livePeak`.
        var peakTick: Int

        var isMeasured: Bool {
            inBand && dwellTicks >= StreamingBenchmark.minimumDwellTicks && generated > 0
        }

        /// The live peak breaks the simulated region's acting-cell budget;
        /// reaching it does not.
        var exceedsCeiling: Bool { livePeak > StreamedWorld.maxActingCellsInSimulatedRegion }

        /// `livePeak / generated` rounded up; nil when unmeasured.
        var factor: Int? {
            isMeasured ? StreamingGrowth.factor(live: livePeak, generated: generated) : nil
        }

        /// The ratio in thousandths, rounded up; nil when unmeasured.
        var ratioThousandths: Int? {
            isMeasured ? StreamingGrowth.ratioThousandths(live: livePeak, generated: generated) : nil
        }

        var line: String {
            "STREAMING_DWELL BAND=\(band) FOCUS=\(focus.x),\(focus.y) DWELL_TICKS=\(dwellTicks) " +
                "GENERATED=\(generated) LIVE_PEAK=\(livePeak) LIVE_END=\(liveEnd) PEAK_TICK=\(peakTick) " +
                "RATIO=\(StreamingGrowth.ratioText(ratioThousandths)) FACTOR=\(factor.map(String.init) ?? "none")"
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

    /// `live / generated` rounded up; nil when `generated` is not positive.
    static func factor(live: Int, generated: Int) -> Int? {
        generated > 0 ? (live + generated - 1) / generated : nil
    }

    /// `live / generated` in thousandths, rounded up; nil when `generated` is
    /// not positive.
    static func ratioThousandths(live: Int, generated: Int) -> Int? {
        generated > 0 ? (live * 1_000 + generated - 1) / generated : nil
    }

    /// A ratio in thousandths as `x.xxx`; `none` when nil.
    static func ratioText(_ thousandths: Int?) -> String {
        thousandths.map { "\($0 / 1_000)." + String(format: "%03d", $0 % 1_000) } ?? "none"
    }

    /// One line per band in band order; a band without a dwell prints `none`.
    static func dwellLines(_ dwell: [Dwell]) -> [String] {
        (0..<StreamedWorldGenerator.bandCount).map { index in
            dwell.first { $0.band == index }?.line ?? "STREAMING_DWELL BAND=\(index) none"
        }
    }

    /// Every band's dwell present in order and measured.
    static func dwellIsComplete(_ dwell: [Dwell]) -> Bool {
        dwell.count == StreamedWorldGenerator.bandCount
            && dwell.enumerated().allSatisfy { index, entry in entry.band == index && entry.isMeasured }
    }

    /// `region` is a full simulated region (`2 * simulatedRadius + 1` chunks
    /// per axis, so the world edge clamped none of it) wholly inside `band`'s
    /// nominal depth; nil (no step yet) is not.
    static func dwellRegionIsInBand(_ region: ChunkRegion?, band: Int) -> Bool {
        guard let region else { return false }
        let side = 2 * StreamedWorld.simulatedRadius + 1
        return region.x.count == side && region.y.count == side && Self.band(of: region) == band
    }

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
