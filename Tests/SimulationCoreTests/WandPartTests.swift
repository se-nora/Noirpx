/// Tests for wand parts, the tier table, and deterministic wand composition.
@testable import SimulationCore
import XCTest

final class WandPartTests: XCTestCase {

    private let seeds: [UInt64] = [0, 1, 42, 0x0123_4567_89AB_CDEF, UInt64.max]

    private let goldenSeed: UInt64 = 0x0123_4567_89AB_CDEF

    private var goldenParts: [WandPart] {
        [
            WandPart(partType: .core, tier: 1, partId: "core.ember"),
            WandPart(partType: .grip, tier: 2, partId: "grip.ash"),
            WandPart(partType: .emitter, tier: 0, partId: "emitter.glass"),
        ]
    }

    private let allFlags: WandPartFlags = [.alwaysCast, .manaFree, .noSpread, .chainCast]

    private func permutations<T>(_ items: [T]) -> [[T]] {
        guard items.count > 1 else { return [items] }
        var result: [[T]] = []
        for index in items.indices {
            var rest = items
            let head = rest.remove(at: index)
            for tail in permutations(rest) {
                result.append([head] + tail)
            }
        }
        return result
    }

    private func compose(_ part: WandPart, seed: UInt64) -> Wand {
        WandComposer.composeWand(parts: [part], baseSeed: seed)
    }

    // MARK: - Tier table

    func testDeltas_exactPerTypeAndTier() {
        XCTAssertEqual(WandPartType.core.rawValue, 0)
        XCTAssertEqual(WandPartType.grip.rawValue, 1)
        XCTAssertEqual(WandPartType.emitter.rawValue, 2)
        XCTAssertEqual(WandPartType.allCases.count, 3)
        XCTAssertEqual(WandPartFlags.alwaysCast.rawValue, 1)
        XCTAssertEqual(WandPartFlags.manaFree.rawValue, 2)
        XCTAssertEqual(WandPartFlags.noSpread.rawValue, 4)
        XCTAssertEqual(WandPartFlags.chainCast.rawValue, 8)

        let expected: [(WandPartType, UInt8, WandStatDeltas)] = [
            (.core, 0, WandStatDeltas(capacityDelta: 2, manaMaxDelta: 30)),
            (.core, 1, WandStatDeltas(capacityDelta: 3, manaMaxDelta: 45)),
            (.core, 2, WandStatDeltas(capacityDelta: 4, manaMaxDelta: 60)),
            (.grip, 0, WandStatDeltas(castDelayDelta: -3, rechargeDelta: -10)),
            (.grip, 1, WandStatDeltas(castDelayDelta: -5, rechargeDelta: -15)),
            (.grip, 2, WandStatDeltas(castDelayDelta: -6, rechargeDelta: -20)),
            (.emitter, 0, WandStatDeltas(manaRegenDelta: 1, spreadDelta: -2)),
            (.emitter, 1, WandStatDeltas(manaRegenDelta: 2, spreadDelta: -3)),
            (.emitter, 2, WandStatDeltas(manaRegenDelta: 2, spreadDelta: -4)),
        ]
        for (type, tier, deltas) in expected {
            XCTAssertEqual(WandPartStats.deltas(for: type, tier: tier), deltas, "\(type) tier \(tier)")
            XCTAssertEqual(WandPart(partType: type, tier: tier, partId: "p").statDeltas, deltas,
                           "part \(type) tier \(tier)")
        }
        XCTAssertEqual(WandPartStats.tierZeroDeltas(for: .core), WandPartStats.deltas(for: .core, tier: 0))
        XCTAssertEqual(WandStatDeltas.zero, WandStatDeltas())
    }

    func testRounding_halfAwayFromZero() {
        let vectors: [(Int, Int, Int)] = [
            (3, 2, 2), (-3, 2, -2), (-9, 2, -5), (9, 2, 5), (1, 2, 1), (-1, 2, -1), (0, 2, 0),
            (1499, 1000, 1), (1500, 1000, 2), (-1500, 1000, -2), (-1499, 1000, -1),
        ]
        for (numerator, denominator, expected) in vectors {
            XCTAssertEqual(WandPartStats.divideRoundingHalfAwayFromZero(numerator, by: denominator), expected,
                           "\(numerator) / \(denominator)")
        }
        XCTAssertEqual(WandPartStats.scaled(-3, tier: 1), -5)
        XCTAssertEqual(WandPartStats.scaled(1, tier: 1), 2)
        XCTAssertEqual(WandPartStats.scaled(30, tier: 1), 45)
        XCTAssertEqual(WandPartStats.scaled(7, tier: 2), 14)
        XCTAssertEqual(WandPartStats.scaled(7, tier: 0), 7)
        XCTAssertEqual(WandPartStats.scaled(7, tier: 200), 14)
    }

    // MARK: - Hashing

    func testFnv1a64_vectors() {
        XCTAssertEqual(WandComposer.fnv1a64(""), 0xcbf2_9ce4_8422_2325)
        XCTAssertEqual(WandComposer.fnv1a64("a"), 0xaf63_dc4c_8601_ec8c)
        XCTAssertEqual(WandComposer.fnv1a64("foobar"), 0x8594_4171_f739_67e8)

        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in Array("é火".utf8) {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01b3
        }
        XCTAssertEqual(WandComposer.fnv1a64("é火"), hash)
    }

    // MARK: - Determinism

    func testCompose_deterministicAcrossSeeds() {
        for seed in seeds {
            XCTAssertEqual(WandComposer.composeWand(parts: goldenParts, baseSeed: seed),
                           WandComposer.composeWand(parts: goldenParts, baseSeed: seed),
                           "seed \(seed)")
            for part in goldenParts {
                XCTAssertEqual(WandComposer.variedDeltas(for: part, baseSeed: seed),
                               WandComposer.variedDeltas(for: part, baseSeed: seed),
                               "seed \(seed) part \(part.partId)")
            }
        }
    }

    func testCompose_goldenLiterals() {
        // Independent reference: .goal/wand_golden_reference.py (SplitMix64 + FNV-1a in Python).
        let wand = WandComposer.composeWand(parts: goldenParts, baseSeed: goldenSeed)
        XCTAssertEqual(wand.capacity, 4)
        XCTAssertEqual(wand.slots.count, 4)
        XCTAssertTrue(wand.slots.allSatisfy { $0 == nil })
        XCTAssertEqual(wand.activeSlotIndex, 0)
        XCTAssertEqual(wand.castDelayTicks, 14)
        XCTAssertEqual(wand.rechargeTimeTicks, 40)
        XCTAssertEqual(wand.manaMax, 79)
        XCTAssertEqual(wand.manaRegenPerTick, 2)
        XCTAssertEqual(wand.spreadDegrees, 8)
    }

    func testCompose_tierIsMeasurable() {
        let seed = goldenSeed
        let coreByTier = (UInt8(0)...2).map { compose(WandPart(partType: .core, tier: $0, partId: "c"), seed: seed) }
        XCTAssertEqual(coreByTier.map(\.capacity), [3, 4, 5])

        let emitterByTier = (UInt8(0)...2).map { compose(WandPart(partType: .emitter, tier: $0, partId: "e"), seed: seed) }
        XCTAssertEqual(emitterByTier.map(\.spreadDegrees), [8, 7, 6])

        let gripLow = compose(WandPart(partType: .grip, tier: 0, partId: "g"), seed: seed)
        let gripHigh = compose(WandPart(partType: .grip, tier: 2, partId: "g"), seed: seed)
        XCTAssertEqual(gripLow.castDelayTicks, 17)
        XCTAssertLessThanOrEqual(gripHigh.castDelayTicks, 15)
        XCTAssertTrue((49...51).contains(gripLow.rechargeTimeTicks), "\(gripLow.rechargeTimeTicks)")
        XCTAssertTrue((38...42).contains(gripHigh.rechargeTimeTicks), "\(gripHigh.rechargeTimeTicks)")

        let coreOnly = WandComposer.composeWand(parts: [WandPart(partType: .core, tier: 2, partId: "c")], baseSeed: seed)
        let gripAndEmitter = WandComposer.composeWand(
            parts: [WandPart(partType: .grip, tier: 2, partId: "g"), WandPart(partType: .emitter, tier: 2, partId: "e")],
            baseSeed: seed)
        XCTAssertNotEqual(coreOnly.capacity, gripAndEmitter.capacity)
        XCTAssertNotEqual(coreOnly.rechargeTimeTicks, gripAndEmitter.rechargeTimeTicks)
        XCTAssertNotEqual(coreOnly.spreadDegrees, gripAndEmitter.spreadDegrees)
    }

    func testCompose_zeroPartsIsBaseWand() {
        for seed in seeds {
            let wand = WandComposer.composeWand(parts: [], baseSeed: seed)
            XCTAssertEqual(wand, WandPartStats.baseStats, "seed \(seed)")
            XCTAssertEqual(wand.capacity, 1)
            XCTAssertEqual(wand.slots, [nil])
            XCTAssertEqual(wand.activeSlotIndex, 0)
            XCTAssertEqual(wand.castDelayTicks, 20)
            XCTAssertEqual(wand.rechargeTimeTicks, 60)
            XCTAssertEqual(wand.manaMax, 30)
            XCTAssertEqual(wand.manaRegenPerTick, 1)
            XCTAssertEqual(wand.spreadDegrees, 10)
        }
    }

    // MARK: - Clamps

    func testCompose_clampsToBounds() {
        for seed in seeds {
            let cores = (0..<10).map { WandPart(partType: .core, tier: 2, partId: "core\($0)") }
            let bigCore = WandComposer.composeWand(parts: cores, baseSeed: seed)
            XCTAssertEqual(bigCore.capacity, 8)
            XCTAssertEqual(bigCore.slots.count, 8)

            let maxParts = (0..<10).map {
                WandPart(partType: .core, tier: 0,
                         statDeltas: WandStatDeltas(capacityDelta: .max, castDelayDelta: .max, rechargeDelta: .max,
                                                    manaMaxDelta: .max, manaRegenDelta: .max, spreadDelta: .max),
                         flags: [], partId: "max\($0)")
            }
            let maxWand = WandComposer.composeWand(parts: maxParts, baseSeed: seed)
            let maxVaried = maxParts.map { WandComposer.variedDeltas(for: $0, baseSeed: seed) }
            XCTAssertEqual(maxWand.capacity, 8)
            XCTAssertEqual(maxWand.slots.count, 8)
            XCTAssertEqual(maxWand.manaMax, 255)
            XCTAssertEqual(maxWand.manaRegenPerTick, 255)
            XCTAssertEqual(maxWand.spreadDegrees, 45)
            XCTAssertEqual(maxWand.castDelayTicks, 20 + maxVaried.reduce(0) { $0 + Int($1.castDelayDelta) })
            XCTAssertEqual(maxWand.rechargeTimeTicks, 60 + maxVaried.reduce(0) { $0 + Int($1.rechargeDelta) })

            let minParts = (0..<10).map {
                WandPart(partType: .grip, tier: 0,
                         statDeltas: WandStatDeltas(capacityDelta: .min, castDelayDelta: .min, rechargeDelta: .min,
                                                    manaMaxDelta: .min, manaRegenDelta: .min, spreadDelta: .min),
                         flags: [], partId: "min\($0)")
            }
            let minWand = WandComposer.composeWand(parts: minParts, baseSeed: seed)
            XCTAssertEqual(minWand.capacity, 1)
            XCTAssertEqual(minWand.slots.count, 1)
            XCTAssertEqual(minWand.castDelayTicks, 0)
            XCTAssertEqual(minWand.rechargeTimeTicks, 0)
            XCTAssertEqual(minWand.manaMax, 1)
            XCTAssertEqual(minWand.manaRegenPerTick, 0)
            XCTAssertEqual(minWand.spreadDegrees, 0)

            let duplicate = WandPart(partType: .grip, tier: 0,
                                     statDeltas: WandStatDeltas(castDelayDelta: .max),
                                     flags: [], partId: "dup")
            let duplicates = Array(repeating: duplicate, count: 1000)
            let duplicateWand = WandComposer.composeWand(parts: duplicates, baseSeed: seed)
            let duplicateVaried = WandComposer.variedDeltas(for: duplicate, baseSeed: seed)
            XCTAssertEqual(duplicateWand.castDelayTicks, 20 + 1000 * Int(duplicateVaried.castDelayDelta))
            XCTAssertEqual(duplicateWand.slots.count, duplicateWand.capacity)

            // Int8 extremes: saturation keeps the varied delta inside 10% of the extreme, never wrapping.
            let lowest = WandPart(partType: .core, tier: 0,
                                  statDeltas: WandStatDeltas(capacityDelta: .min), flags: [], partId: "low")
            let highest = WandPart(partType: .core, tier: 0,
                                   statDeltas: WandStatDeltas(capacityDelta: .max), flags: [], partId: "high")
            XCTAssertTrue((-128 ... -115).contains(WandComposer.variedDeltas(for: lowest, baseSeed: seed).capacityDelta))
            XCTAssertTrue((114...127).contains(WandComposer.variedDeltas(for: highest, baseSeed: seed).capacityDelta))
        }
    }

    func testTier_clampsAboveTwo() {
        for type in WandPartType.allCases {
            for tier in [UInt8(3), UInt8(255)] {
                let part = WandPart(partType: type, tier: tier, partId: "clamp")
                XCTAssertEqual(part.tier, 2)
                XCTAssertEqual(part.statDeltas, WandPartStats.deltas(for: type, tier: 2))
                XCTAssertEqual(WandPartStats.deltas(for: type, tier: tier), WandPartStats.deltas(for: type, tier: 2))
            }
        }

        let verbatim = WandStatDeltas(capacityDelta: 7, castDelayDelta: -300, rechargeDelta: 12,
                                      manaMaxDelta: -9, manaRegenDelta: 4, spreadDelta: -6)
        let memberwise = WandPart(partType: .grip, tier: 9, statDeltas: verbatim, flags: .noSpread, partId: "m")
        XCTAssertEqual(memberwise.tier, 2)
        XCTAssertEqual(memberwise.statDeltas, verbatim)

        let state = WandPart.SaveState(partType: .emitter, tier: 9, statDeltas: verbatim,
                                       flags: [.manaFree, .chainCast], partId: "saved")
        let restored = WandPart(saveState: state)
        XCTAssertEqual(restored.tier, 2)
        XCTAssertEqual(restored.partType, .emitter)
        XCTAssertEqual(restored.statDeltas, verbatim)
        XCTAssertEqual(restored.flags, [.manaFree, .chainCast])
        XCTAssertEqual(restored.partId, "saved")
        XCTAssertEqual(restored.saveState.tier, 2)
    }

    func testCompose_orderIndependent() {
        let sets: [[WandPart]] = [
            goldenParts,
            [WandPart(partType: .core, tier: 2, partId: "a"),
             WandPart(partType: .core, tier: 0, partId: "b"),
             WandPart(partType: .grip, tier: 1, partId: "c")],
        ]
        for seed in seeds {
            for set in sets {
                let reference = WandComposer.composeWand(parts: set, baseSeed: seed)
                for ordering in permutations(set) {
                    XCTAssertEqual(WandComposer.composeWand(parts: ordering, baseSeed: seed), reference,
                                   "seed \(seed)")
                }
            }
        }
    }

    // MARK: - Variance

    func testVariance_withinTenPercent() {
        for type in WandPartType.allCases {
            for tier in UInt8(0)...2 {
                for partId in ["", "x", "ß🔮"] {
                    for seed in seeds {
                        let part = WandPart(partType: type, tier: tier, partId: partId)
                        let varied = WandComposer.variedDeltas(for: part, baseSeed: seed)
                        let base = part.statDeltas
                        let label = "\(type) tier \(tier) id '\(partId)' seed \(seed)"
                        assertWithinTenPercent(Int(varied.capacityDelta), of: Int(base.capacityDelta), label)
                        assertWithinTenPercent(Int(varied.castDelayDelta), of: Int(base.castDelayDelta), label)
                        assertWithinTenPercent(Int(varied.rechargeDelta), of: Int(base.rechargeDelta), label)
                        assertWithinTenPercent(Int(varied.manaMaxDelta), of: Int(base.manaMaxDelta), label)
                        assertWithinTenPercent(Int(varied.manaRegenDelta), of: Int(base.manaRegenDelta), label)
                        assertWithinTenPercent(Int(varied.spreadDelta), of: Int(base.spreadDelta), label)
                        XCTAssertEqual(varied.capacityDelta, base.capacityDelta, label)
                    }
                }
            }
        }

        var seen: Set<Int8> = []
        for seed in UInt64(0)..<64 {
            let part = WandPart(partType: .core, tier: 0,
                                statDeltas: WandStatDeltas(manaMaxDelta: 100), flags: [], partId: "wide")
            let varied = WandComposer.variedDeltas(for: part, baseSeed: seed)
            XCTAssertTrue((90...110).contains(varied.manaMaxDelta), "seed \(seed): \(varied.manaMaxDelta)")
            seen.insert(varied.manaMaxDelta)
        }
        XCTAssertTrue(seen.contains { $0 != 100 })
    }

    private func assertWithinTenPercent(_ value: Int, of delta: Int, _ label: String,
                                        file: StaticString = #filePath, line: UInt = #line) {
        let low = WandPartStats.divideRoundingHalfAwayFromZero(delta * 900, by: 1000)
        let high = WandPartStats.divideRoundingHalfAwayFromZero(delta * 1100, by: 1000)
        XCTAssertTrue((min(low, high)...max(low, high)).contains(value),
                      "\(label): \(value) outside \(min(low, high))...\(max(low, high)) for delta \(delta)",
                      file: file, line: line)
    }

    // MARK: - Flags

    func testFlags_areUnionedAndLeaveStatsUnchanged() {
        for seed in seeds {
            var plain: [WandPart] = []
            var flagged: [WandPart] = []
            for type in WandPartType.allCases {
                for tier in UInt8(0)...2 {
                    let id = "\(type)-\(tier)"
                    plain.append(WandPart(partType: type, tier: tier, partId: id, flags: []))
                    flagged.append(WandPart(partType: type, tier: tier, partId: id, flags: allFlags))
                }
            }
            let plainWand = WandComposer.composeWand(parts: plain, baseSeed: seed)
            var flaggedWand = WandComposer.composeWand(parts: flagged, baseSeed: seed)
            XCTAssertEqual(plainWand.flags, [], "seed \(seed)")
            XCTAssertEqual(flaggedWand.flags, allFlags, "seed \(seed)")
            flaggedWand.flags = []
            XCTAssertEqual(plainWand, flaggedWand, "seed \(seed)")
            for (a, b) in zip(plain, flagged) {
                XCTAssertEqual(WandComposer.variedDeltas(for: a, baseSeed: seed),
                               WandComposer.variedDeltas(for: b, baseSeed: seed))
            }
        }
    }

    // MARK: - Save state

    func testSaveState_roundTripsAllTypesAndTiers() {
        var flagBits: UInt8 = 0
        for type in WandPartType.allCases {
            for tier in UInt8(0)...2 {
                let part = WandPart(partType: type, tier: tier, partId: "\(type)-é-火-🔮-\(tier)",
                                    flags: WandPartFlags(rawValue: flagBits & 0x0F))
                flagBits &+= 5
                let state = part.saveState
                XCTAssertEqual(state.partType, part.partType)
                XCTAssertEqual(state.tier, part.tier)
                XCTAssertEqual(state.statDeltas, part.statDeltas)
                XCTAssertEqual(state.flags, part.flags)
                XCTAssertEqual(state.partId, part.partId)
                XCTAssertEqual(WandPart(saveState: state), part)
            }
        }
    }

    func testSaveState_isEquatableAndSendable() {
        func requireEquatableSendable<T: Equatable & Sendable>(_: T.Type) {}
        requireEquatableSendable(WandPart.SaveState.self)
        requireEquatableSendable(WandPart.self)
        requireEquatableSendable(WandStatDeltas.self)
        requireEquatableSendable(WandPartFlags.self)
        requireEquatableSendable(WandPartType.self)
    }
}
