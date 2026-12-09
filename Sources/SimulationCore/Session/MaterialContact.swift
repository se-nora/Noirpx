/// Detection rules for material-contact audio on the scan schedule.
enum MaterialContact {
    /// Maximum material-contact events played per tick.
    static let eventCap = 16
    /// Minimum ticks between two burning events of one bucket.
    static let fireMinimumInterval: UInt64 = 10
    /// Intensity of a sustained burning event.
    static let sustainedFireIntensity: UInt8 = 96

    /// Materials whose actions can produce a contact event.
    static func isActor(_ material: Material) -> Bool {
        switch material {
        case .lava, .acid, .blood, .fire, .pitch, .oil, .magicLiquid, .corpse:
            return true
        case .empty, .solid, .sand, .water, .steam, .slime, .ice, .gunpowder, .gold,
             .sanctuaryWall, .crystal, .bone, .ash:
            return false
        }
    }

    /// Materials that carry a burning thermal state.
    static func canBurn(_ material: Material) -> Bool {
        switch material {
        case .pitch, .oil, .blood, .corpse:
            return true
        case .empty, .solid, .sand, .water, .fire, .steam, .lava, .acid, .slime, .ice,
             .gunpowder, .gold, .magicLiquid, .sanctuaryWall, .crystal, .bone, .ash:
            return false
        }
    }

    /// Classifies one action of `actor` at `source`. Call it before any of the
    /// action's writes apply: `materialAt` must return pre-write materials.
    static func classify(actor: Material, source: CellPosition, sourceIsBurning: Bool,
                         writes: [(CellPosition, Material)],
                         materialAt: (CellPosition) -> Material) -> ContactOutcome {
        var sourceCleared = false
        var actorPlacedElsewhere = false
        for (position, newMaterial) in writes {
            if position == source {
                if newMaterial == .empty { sourceCleared = true }
                continue
            }
            if newMaterial == actor {
                actorPlacedElsewhere = true
                continue
            }
            switch actor {
            case .lava:
                if newMaterial == .steam && materialAt(position) == .water {
                    return .reaction(other: .water, position: position, intensity: 200)
                }
            case .acid:
                if newMaterial == .empty {
                    let previous = materialAt(position)
                    if previous != .empty {
                        return .reaction(other: previous, position: position, intensity: 180)
                    }
                }
            case .blood:
                if newMaterial == .empty && materialAt(position) == .slime {
                    return .reaction(other: .slime, position: position, intensity: 160)
                }
                if newMaterial == .steam && sourceIsBurning && materialAt(position) == .water {
                    return .reaction(other: .water, position: position, intensity: 150)
                }
            case .fire:
                if newMaterial == .steam && materialAt(position) == .water {
                    return .reaction(other: .water, position: position, intensity: 150)
                }
            case .pitch, .oil, .corpse:
                if newMaterial == .steam && sourceIsBurning && materialAt(position) == .water {
                    return .reaction(other: .water, position: position, intensity: 150)
                }
            case .magicLiquid:
                let previous = materialAt(position)
                if previous != newMaterial {
                    return .reaction(other: previous, position: position, intensity: 140)
                }
            case .empty, .solid, .sand, .water, .steam, .slime, .ice, .gunpowder, .gold,
                 .sanctuaryWall, .crystal, .bone, .ash:
                break
            }
        }
        if (actor == .fire || sourceIsBurning) && !(sourceCleared && !actorPlacedElsewhere) {
            return .burning
        }
        return .none
    }
}

extension Simulation {
    /// Capacity of the candidate buffer; read back by tests.
    var contactCandidateCapacity: Int { contactCandidates.capacity }

    /// Empties the candidate buffer at the start of a scan pass with a sink attached.
    mutating func resetContactCandidates() {
        contactCandidates.removeAll(keepingCapacity: true)
        if contactCandidates.capacity < MaterialContact.eventCap {
            contactCandidates.reserveCapacity(MaterialContact.eventCap)
        }
    }

    /// Whether a burning event of `bucket` may play on `nextTick`. An entry at or
    /// after `nextTick` (only after an older save is loaded) counts as absent.
    func isFireDue(_ bucket: ContactBucket, nextTick: UInt64) -> Bool {
        guard let last = fireCadence[bucket], last < nextTick else { return true }
        return nextTick - last >= MaterialContact.fireMinimumInterval
    }

    /// Keeps the best `eventCap` candidates in rank order, one per group; the
    /// first candidate of a group in scan order wins.
    mutating func offerContact(_ candidate: ContactCandidate) {
        if contactCandidates.contains(where: { $0.group == candidate.group }) { return }
        if contactCandidates.count == MaterialContact.eventCap {
            guard let last = contactCandidates.last, candidate.ranksBefore(last) else { return }
            contactCandidates.removeLast()
        }
        let index = contactCandidates.firstIndex { candidate.ranksBefore($0) } ?? contactCandidates.count
        contactCandidates.insert(candidate, at: index)
    }

    /// Plays the buffered candidates in rank order after the material pass and
    /// records each played burning bucket's tick.
    mutating func drainContactCandidates(nextTick: UInt64) {
        guard let playback = audioPlayback else { return }
        for candidate in contactCandidates {
            playback.play(.materialContact(material: candidate.material,
                                           secondaryMaterial: candidate.secondaryMaterial,
                                           position: candidate.position,
                                           intensity: candidate.intensity,
                                           tick: nextTick))
            if case .burning(let bucket) = candidate.group {
                fireCadence[bucket] = nextTick
            }
        }
        contactCandidates.removeAll(keepingCapacity: true)
        if nextTick % MaterialContact.fireMinimumInterval == 0 {
            fireCadence = fireCadence.filter {
                $0.value <= nextTick && nextTick - $0.value < MaterialContact.fireMinimumInterval
            }
        }
    }
}
