/// Detection rules for material-contact audio on both schedules.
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

    /// Whether a burning event may play on `nextTick` when its bucket last played
    /// on `lastPlayed`. An entry at or after `nextTick` (only after an older save is
    /// loaded) counts as absent.
    static func isFireDue(lastPlayed: UInt64?, nextTick: UInt64) -> Bool {
        guard let last = lastPlayed, last < nextTick else { return true }
        return nextTick - last >= fireMinimumInterval
    }

    /// Keeps the best `eventCap` candidates of `buffer` in rank order, one per
    /// group. A held candidate of the same group is replaced in place only by a
    /// smaller key, so equal keys keep the first offer.
    static func offer(_ candidate: ContactCandidate, into buffer: inout [ContactCandidate]) {
        if let heldIndex = buffer.firstIndex(where: { $0.group == candidate.group }) {
            if candidate.key < buffer[heldIndex].key { buffer[heldIndex] = candidate }
            return
        }
        if buffer.count == eventCap {
            guard let last = buffer.last, candidate.ranksBefore(last) else { return }
            buffer.removeLast()
        }
        let index = buffer.firstIndex { candidate.ranksBefore($0) } ?? buffer.count
        buffer.insert(candidate, at: index)
    }

    /// Offers every candidate of `source` into `buffer`, in order. Used once per
    /// worker after each phase; the result is the same for any split of
    /// candidates into sources and any order of sources.
    static func fold(_ source: [ContactCandidate], into buffer: inout [ContactCandidate]) {
        for candidate in source {
            offer(candidate, into: &buffer)
        }
    }
}

extension Simulation {
    /// Capacity of the candidate buffer; read back by tests.
    var contactCandidateCapacity: Int { contactCandidates.capacity }

    /// Empties the candidate buffer at the start of a material pass with a sink attached.
    mutating func resetContactCandidates() {
        contactCandidates.removeAll(keepingCapacity: true)
        if contactCandidates.capacity < MaterialContact.eventCap {
            contactCandidates.reserveCapacity(MaterialContact.eventCap)
        }
    }

    /// Whether a burning event of `bucket` may play on `nextTick`.
    func isFireDue(_ bucket: ContactBucket, nextTick: UInt64) -> Bool {
        MaterialContact.isFireDue(lastPlayed: fireCadence[bucket], nextTick: nextTick)
    }

    /// Offers a scan candidate into the tick's buffer (see `MaterialContact.offer`).
    mutating func offerContact(_ candidate: ContactCandidate) {
        MaterialContact.offer(candidate, into: &contactCandidates)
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
