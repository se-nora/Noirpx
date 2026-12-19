import Foundation
import GamePresentation

/// Writes the chosen zero-based video frames of a scenario render as PNGs
/// beside the MP4, `<dir>/<stem>.frame-<NN>.png`, from the exact pixel array
/// the encoder received. `NN` is zero-padded to the digit count of the frame
/// count, so the files sort.
///
/// Tradeoff: a failed run deletes the PNGs it wrote, so a pre-existing PNG of
/// the same name that this run overwrote is gone afterwards; files the run
/// never wrote (such as `x.frame-07.png` when frame 7 was not listed) are never
/// touched. A SIGINT leaves the final-named PNGs of the frames already
/// rendered, because the stream's interrupt handler only removes the MP4
/// partial: rerun after an interrupt.
struct FrameExport {
    private let directory: String
    private let stem: String
    private let padding: Int
    private let indices: Set<Int>
    /// Paths in write order, each recorded before its PNG is written so a
    /// failed write is still cleaned up.
    private(set) var writtenPaths: [String] = []

    init(outPath: String, indices: [Int], frameCount: Int) {
        let url = URL(fileURLWithPath: outPath)
        directory = url.deletingLastPathComponent().path
        stem = url.deletingPathExtension().lastPathComponent
        padding = String(frameCount).count
        self.indices = Set(indices)
    }

    func path(index: Int) -> String {
        let number = String(index)
        let padded = String(repeating: "0", count: max(0, padding - number.count)) + number
        return URL(fileURLWithPath: directory).appendingPathComponent("\(stem).frame-\(padded).png").path
    }

    /// Writes frame `frameIndex` when it is listed; does nothing otherwise.
    mutating func capture(frameIndex: Int, pixels: [UInt8], width: Int, height: Int) throws {
        guard indices.contains(frameIndex) else { return }
        let target = path(index: frameIndex)
        writtenPaths.append(target)
        try PNGWriter.write(pixels, width: width, height: height, to: target)
    }

    /// Unlinks every PNG this run wrote. Never removes a directory.
    func discard() {
        for path in writtenPaths { unlink(path) }
    }
}
