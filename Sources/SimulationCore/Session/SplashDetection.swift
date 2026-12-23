/// Detection rules for liquid impact splashes.
enum SplashDetection {
    /// Slowest stored fall speed, in Q8 cells per tick, that splashes.
    static let impactSpeedThresholdQ8: Int32 = 512
    /// Cells without a gap, counted down from the surface, that count as support.
    static let supportDepthLimit = 64
    /// Q8 speed units per intensity step: the threshold plays at 128 and the
    /// terminal speed of water, 768, at 192.
    private static let speedPerIntensityStepQ8: Int32 = 4

    /// Materials whose fall can end in a splash.
    static func isFaller(_ material: Material) -> Bool {
        material == .sand || material == .water
    }

    /// Splash intensity of a stop at `speedQ8`.
    static func intensity(speedQ8: Int32) -> UInt8 {
        UInt8(clamping: speedQ8 / speedPerIntensityStepQ8)
    }

    /// The stop `action` gives the falling `material` cell at `source`, or nil when
    /// the cell was at rest or keeps falling. `previousMotion` is the motion stored
    /// before the action applies.
    static func fallStop(of action: MaterialAction, material: Material, source: CellPosition,
                         previousMotion: MaterialMotionState) -> FallStop? {
        guard previousMotion != .zero else { return nil }
        if let verticalMove = action.verticalMove {
            guard verticalMove.motion == .zero else { return nil }
            let destination = verticalMove.destination
            return FallStop(position: destination,
                            liquidCell: CellPosition(x: destination.x, y: destination.y - 1),
                            isInPlace: false, canSplash: true)
        }
        guard action.motionWrites.contains(where: { $0.0 == source && $0.1 == .zero }) else { return nil }
        let liquidCell = CellPosition(x: source.x, y: source.y - 1)
        guard let placed = action.writes.first(where: { $0.0 != source && $0.1 == material })?.0 else {
            return FallStop(position: source, liquidCell: liquidCell, isInPlace: true, canSplash: true)
        }
        if placed == liquidCell {
            return FallStop(position: liquidCell, liquidCell: liquidCell, isInPlace: false, canSplash: true)
        }
        // Water that hits a surface spreads over it; sand slides off without sinking in.
        return FallStop(position: source, liquidCell: liquidCell, isInPlace: false, canSplash: material == .water)
    }

    /// The resting liquid `stop` hit fast enough to splash, or nil. Call it before
    /// any of the action's writes apply. `blocker` is the material of
    /// `stop.liquidCell`, nil when that cell is frozen or out of bounds.
    static func liquidHit(by stop: FallStop, speedQ8: Int32, blocker: Material?,
                          blockerMotion: @autoclosure () -> MaterialMotionState,
                          blockerMoved: @autoclosure () -> Bool) -> Material? {
        guard stop.canSplash, speedQ8 >= impactSpeedThresholdQ8,
              let blocker, blocker.isLiquid,
              blockerMotion() == .zero, !blockerMoved() else { return nil }
        return blocker
    }
}

extension Simulation {
    /// Offers the tick's splashes whose liquid held: it did not itself stop in place
    /// this tick and it is supported. Runs once after the material pass, before the
    /// contact candidates are drained, and leaves both splash buffers empty.
    mutating func offerSupportedSplashes(activeChunks: ChunkRegion?) {
        defer {
            splashCandidates.removeAll(keepingCapacity: true)
            inPlaceStops.removeAll(keepingCapacity: true)
        }
        guard !splashCandidates.isEmpty else { return }
        let stoppedInPlace = Set(inPlaceStops)
        for candidate in splashCandidates
        where !stoppedInPlace.contains(candidate.liquidCell)
            && isSplashSupported(candidate.liquidCell, activeChunks: activeChunks) {
            MaterialContact.offer(candidate.contact, into: &contactCandidates)
        }
    }

    /// Whether the column from `liquidCell` down rests on something: static
    /// material, a frozen chunk, the coordinate bound, or
    /// `SplashDetection.supportDepthLimit` cells without a gap.
    func isSplashSupported(_ liquidCell: CellPosition, activeChunks: ChunkRegion?) -> Bool {
        for depth in 0..<SplashDetection.supportDepthLimit {
            let position = CellPosition(x: liquidCell.x, y: liquidCell.y - depth)
            guard isInBounds(position),
                  activeChunks?.contains(SimulationGrid.locate(position).0) ?? true else { return true }
            switch material(at: position).properties.phase {
            case .static:
                return true
            case .empty, .gas, .energy:
                return false
            case .liquid, .powder:
                continue
            }
        }
        return true
    }
}
