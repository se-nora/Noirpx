/// Rules for replacing the active wand with one assembled from carried parts.
///
/// Pure: a preview and the commit call the same functions, so equal inputs give
/// equal wands.
public enum WandAssembly {
    /// Composes a wand from the three chosen carried parts and moves the current
    /// wand's spells into its first slots, in slot order and ready to fire. The
    /// selected spell stays selected; an empty selected slot selects slot 0.
    /// The wand records the three parts as `Wand.installedParts`.
    public static func plan(carried: [WandPart],
                            coreId: String,
                            gripId: String,
                            emitterId: String,
                            currentWand: Wand,
                            baseSeed: UInt64,
                            fasterManaRegen: Bool) -> Result<WandAssemblyPlan, WandAssemblyRefusal> {
        var parts: [WandPart] = []
        for (id, type) in [(coreId, WandPartType.core), (gripId, .grip), (emitterId, .emitter)] {
            guard let part = carried.first(where: { $0.partId == id }) else {
                return .failure(.unknownPart(id: id))
            }
            guard part.partType == type else {
                return .failure(.wrongPartType(id: id, expected: type, actual: part.partType))
            }
            parts.append(part)
        }

        var wand = WandComposer.composeWand(parts: parts, baseSeed: baseSeed)
        wand.installedParts = InstalledWandParts(core: parts[0].saveState,
                                                 grip: parts[1].saveState,
                                                 emitter: parts[2].saveState)
        let spells = currentWand.slots.compactMap { $0 }
        guard spells.count <= wand.capacity else {
            return .failure(.spellOverflow(spells: spells.count, capacity: wand.capacity))
        }
        for (index, spell) in spells.enumerated() {
            var entry = spell
            entry.cooldownRemaining = 0
            entry.modifierApplied = false
            wand.slots[index] = entry
        }
        if currentWand.activeSpell != nil {
            wand.activeSlotIndex = currentWand.slots[..<currentWand.activeSlotIndex].compactMap { $0 }.count
        }

        let baseManaRegen = wand.manaRegenPerTick
        if fasterManaRegen {
            wand.manaRegenPerTick = FasterManaRegenEffect.boostedRegen(baseManaRegen)
        }
        return .success(WandAssemblyPlan(wand: wand,
                                         baseManaRegen: baseManaRegen,
                                         consumedPartIds: [coreId, gripId, emitterId]))
    }

    /// The highest-tier carried part of each type, the earliest collected on a
    /// tie. A type with no carried part has no entry.
    public static func defaultSelection(carried: [WandPart]) -> [WandPartType: String] {
        var best: [WandPartType: WandPart] = [:]
        for part in carried {
            if let current = best[part.partType], current.tier >= part.tier { continue }
            best[part.partType] = part
        }
        return best.mapValues { $0.partId }
    }

    /// `selection` with the shown part of `type` (see `resolved`) replaced by the
    /// next carried part of that type, wrapping around.
    public static func cycled(_ selection: [WandPartType: String],
                              type: WandPartType,
                              carried: [WandPart]) -> [WandPartType: String] {
        var result = resolved(selection, carried: carried)
        let ids = carried.filter { $0.partType == type }.map { $0.partId }
        if let shown = result[type], let index = ids.firstIndex(of: shown) {
            result[type] = ids[(index + 1) % ids.count]
        }
        return result
    }

    /// `selection` repaired against `carried`: an id is kept only when a carried
    /// part of that type has it, else the type's default applies.
    public static func resolved(_ selection: [WandPartType: String],
                                carried: [WandPart]) -> [WandPartType: String] {
        var result = defaultSelection(carried: carried)
        for (type, id) in selection where carried.first(where: { $0.partId == id })?.partType == type {
            result[type] = id
        }
        return result
    }
}
