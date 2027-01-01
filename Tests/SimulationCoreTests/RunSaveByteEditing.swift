@testable import SimulationCore

/// Helpers for tests that read or patch run save bytes. A patched save is sealed
/// again, so decoding reaches the check the patch targets instead of stopping at
/// the whole-file checksum.

/// The header and content of a run save, without its checksum. Offsets into the
/// result are the same in the file.
func runContent(_ file: [UInt8]) -> [UInt8] {
    Array(file.dropLast(SaveChecksum.byteCount))
}

/// `file` with `edit` applied to its header and content, then given the matching
/// payload size and checksum. Inside `edit`, `bytes.count` is the content end.
func editingRunContent(_ file: [UInt8], _ edit: (inout [UInt8]) throws -> Void) rethrows -> [UInt8] {
    var bytes = runContent(file)
    try edit(&bytes)
    bytes += repeatElement(0, count: SaveChecksum.byteCount)
    writePayloadByteCount(into: &bytes)
    SaveChecksum.seal(&bytes)
    return bytes
}

/// A run save as format 7 framed it: the same header and content, labelled 7,
/// with no checksum. Byte pins taken over it move only with the header's other
/// words and the content, not with the format number.
func formatSevenProjection(_ file: [UInt8]) -> [UInt8] {
    var bytes = runContent(file)
    writePayloadByteCount(into: &bytes)
    bytes[4] = 7
    bytes[5] = 0
    return bytes
}

/// `simulation` saved in the run format, with `run` supplying the rest of the
/// save, and loaded into a fresh simulation. Unlike the cave world format, the
/// run format keeps the motion of falling cells. Both must have one seed.
func reloadedThroughRunSave(_ simulation: Simulation, carriedBy run: CaveRun) throws -> Simulation {
    var run = run
    run.simulation = simulation
    let codec = SaveCodec()
    var restored = Simulation(seed: simulation.snapshot.seed)
    try restored.loadRunSaveState(codec.decodeRun(codec.encodeRun(run)))
    return restored
}

func writePayloadByteCount(into bytes: inout [UInt8]) {
    let payloadByteCount = UInt32(bytes.count - SaveCodec.headerByteCount)
    for shift in stride(from: 0, to: 32, by: 8) {
        bytes[12 + shift / 8] = UInt8(truncatingIfNeeded: payloadByteCount >> shift)
    }
}
